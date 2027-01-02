/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSOpenGLContext.h>
#import <AppKit/NSOpenGLPixelBuffer.h>
#import <AppKit/NSOpenGLPixelFormat.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSView.h>
#import <AppKit/NSWindow-Private.h>
#import <AppKit/AKThreadShared.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/CGLInternal.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreFoundation/CFNotificationCenter.h>
#import <objc/runtime.h>
#include <pthread.h>
#include <limits.h>

@interface NSOpenGLContext (private)
- (void) _clearCurrentContext;
- (void) _startObservingView;
- (void) _stopObservingView;
- (void) _applyPendingViewportReset;
- (void) _restoreCurrentContext: (NSOpenGLContext *) current;
- (void) _updateSubwindowOpacity;
- (void) _setPixelBufferReference: (NSOpenGLPixelBuffer *) buffer;
@end

@interface _NSOpenGLViewContextEntry : NSObject {
@public
    id _context;
}
@end

@implementation _NSOpenGLViewContextEntry
- (void) dealloc {
    objc_storeWeak(&_context, nil);
    [super dealloc];
}
@end

@implementation NSOpenGLContext

// The contexts that have a view, so that AppKit can find the ones attached to
// the views of a window (see +_updateContextsAttachedToWindow:). Each entry
// refers to its context through a zeroing weak reference: a context removes
// itself when its view is cleared and in dealloc, and a context that is
// already deallocating on another thread reads back as nil, so it is never
// retained again while it is being destroyed.
static NSMutableArray *_viewContexts;

static pthread_once_t _registerViewContextOnce = PTHREAD_ONCE_INIT;

static void _registerViewContextInit(void) {
    void *array = [[NSMutableArray alloc] init];
    __atomic_store_n((void **) &_viewContexts, array, __ATOMIC_RELEASE);
}

static void _registerViewContext(NSOpenGLContext *context, BOOL attached) {
    pthread_once(&_registerViewContextOnce, _registerViewContextInit);
    @synchronized(_viewContexts) {
        // Drop this context's entry and any entry whose context is gone.
        for (NSUInteger i = [_viewContexts count]; i > 0; i--) {
            _NSOpenGLViewContextEntry *entry = [_viewContexts objectAtIndex: i - 1];
            id existing = objc_loadWeak(&entry->_context);
            if (existing == nil || existing == context)
                [_viewContexts removeObjectAtIndex: i - 1];
        }
        if (attached) {
            _NSOpenGLViewContextEntry *entry = [[_NSOpenGLViewContextEntry alloc] init];
            objc_storeWeak(&entry->_context, context);
            [_viewContexts addObject: entry];
            [entry release];
        }
    }
}

// Returns the contexts attached to views of window. The weak references are
// loaded under _viewContexts and filtered outside the lock so overridden
// -view or -window implementations cannot invert locks.
+ (NSArray *) _contextsAttachedToWindow: (NSWindow *) window {
    NSMutableArray *viewContexts = (NSMutableArray *) __atomic_load_n((void **) &_viewContexts, __ATOMIC_ACQUIRE);
    if (viewContexts == nil || window == nil)
        return nil;
    NSMutableArray *all = [NSMutableArray array];
    @synchronized(viewContexts) {
        for (_NSOpenGLViewContextEntry *entry in viewContexts) {
            NSOpenGLContext *context = objc_loadWeak(&entry->_context);
            if (context != nil)
                [all addObject: context];
        }
    }
    NSMutableArray *attached = [NSMutableArray array];
    for (NSOpenGLContext *context in all) {
        if ([[context view] window] == window)
            [attached addObject: context];
    }
    return attached;
}

// Sends -update to each context attached to a view of the window. It goes
// through normal dispatch, so a subclass that overrides -update sees the call.
// The contexts are retained through their weak references, which fail for one
// that is being deallocated.
+ (void) _updateContextsAttachedToWindow: (NSWindow *) window {
    for (NSOpenGLContext *context in [self _contextsAttachedToWindow: window])
        [context update];
}

static inline NSOpenGLContext *_currentContext() {
    return (NSOpenGLContext *) AKThreadSharedInstanceIfExists(
            @"NSOpenGLContext");
}

static void _setCurrentContext(NSOpenGLContext *context) {
    AKThreadSetSharedObject(context, @"NSOpenGLContext");
}

static inline void _clearCurrentContext() {
    [_currentContext() _clearCurrentContext];
    _setCurrentContext(nil);
}

+ (NSOpenGLContext *) currentContext {
    return _currentContext();
}

+ (void) clearCurrentContext {
    _clearCurrentContext();
}

- initWithFormat: (NSOpenGLPixelFormat *) pixelFormat
        shareContext: (NSOpenGLContext *) shareContext
{
    CGLError error;

    if (_pixelFormat != nil) {
        // Cocoa's NSOpenGLContext can withstand a double init and I know of at
        // least one app that does it Maybe Cocoa just leaks, we don't
        [_pixelFormat release];
        _pixelFormat = nil;
        CGLReleaseContext(_glContext);
        _glContext = NULL;
    }

    _pixelFormat = [pixelFormat retain];
    if ((error = CGLCreateContext(
                 [_pixelFormat CGLPixelFormatObj], [shareContext CGLContextObj],
                 (CGLContextObj *) &_glContext)) != kCGLNoError) {
        [self release];
        return nil;
    }

    return self;
}

// Wraps a context created with the CGL API. The wrapper owns one reference of
// the CGL context, which dealloc gives back.
- (instancetype) initWithCGLContextObj: (CGLContextObj) context {
    if (context == NULL) {
        [self release];
        return nil;
    }

    if (_glContext != NULL) {
        CGLReleaseContext(_glContext);
        _glContext = NULL;
    }
    [_pixelFormat release];
    _pixelFormat = [[NSOpenGLPixelFormat alloc] initWithCGLPixelFormatObj: CGLGetPixelFormat(context)];
    [self _setPixelBufferReference: nil];
    _glContext = CGLRetainContext(context);
    return self;
}

- (void) dealloc {
    _registerViewContext(self, NO);
    [self _stopObservingView];
    // FIXME: this doesn't actually work because if we are the current context
    // we're retained by the thread shared object dict
    if (_currentContext() == self)
        _clearCurrentContext();
    [_pixelFormat release];
    [NS_EXTRA(NSOpenGLContext, self)->_pixelBuffer release];

    [self _stopObservingPresentation];
    if (NS_EXTRA(NSOpenGLContext, self)->_cglWindow != NULL) {
        CGLDestroyWindow(NS_EXTRA(NSOpenGLContext, self)->_cglWindow);
    }
    if (NS_EXTRA(NSOpenGLContext, self)->_surfaceID != 0)
        _CGSRemoveWindowSurface(NS_EXTRA(NSOpenGLContext, self)->_surfaceID);
    objc_storeWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_subwindowWindow, nil);
    [NS_EXTRA(NSOpenGLContext, self)->_subwindow release];
    objc_storeWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_view, nil);

    CGLReleaseContext(_glContext);
    NS_EXTRA_FREE(NSOpenGLContext, self);
    [super dealloc];
}

- (NSView *) view {
    return objc_loadWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_view);
}

- (NSOpenGLPixelBuffer *) pixelBuffer {
    CGLContextObj context = _glContext;
    if (CGLLockContext(context) != kCGLNoError)
        return nil;
    CGLPBufferObj pbuffer = NULL;
    CGLGetPBuffer(context, &pbuffer, NULL, NULL, NULL);
    NSOpenGLPixelBuffer *buffer = NS_EXTRA(NSOpenGLContext, self)->_pixelBuffer;
    if ([buffer CGLPBufferObj] != pbuffer) {
        buffer = pbuffer ? [[[NSOpenGLPixelBuffer alloc] initWithCGLPBufferObj: pbuffer] autorelease] : nil;
        [self _setPixelBufferReference: buffer];
    }
    CGLUnlockContext(context);
    return buffer;
}

- (unsigned long) pixelBufferCubeMapFace {
    CGLPBufferObj pbuffer = NULL;
    GLenum face = 0;
    CGLGetPBuffer(_glContext, &pbuffer, &face, NULL, NULL);
    return pbuffer ? face : 0;
}

- (long) pixelBufferMipMapLevel {
    CGLPBufferObj pbuffer = NULL;
    GLint level = 0;
    CGLGetPBuffer(_glContext, &pbuffer, NULL, &level, NULL);
    return pbuffer ? level : 0;
}

- (void *) CGLContextObj {
    return _glContext;
}

- (void) getValues: (GLint *) vals
        forParameter: (NSOpenGLContextParameter) parameter
{
    CGLGetParameter(_glContext, (CGLContextParameter)parameter, vals);
}

- (void) setValues: (const GLint *) vals
        forParameter: (NSOpenGLContextParameter) parameter
{
    CGLSetParameter(_glContext, (CGLContextParameter)parameter, vals);
    if (parameter == NSOpenGLContextParameterSurfaceOpacity)
        [self _updateSubwindowOpacity];
}

// The surface of a context is shown opaque, whatever the alpha it draws (as its destination alpha is for the
// application's own use), unless the surface opacity parameter was set to 0 (NSOpenGLCPSurfaceOpacity).
- (void) _updateSubwindowOpacity {
    CGSubWindow *subwindow = NS_EXTRA(NSOpenGLContext, self)->_subwindow;
    GLint opacity = 1;

    if (subwindow == nil || ![subwindow respondsToSelector: @selector(setOpaque:)])
        return;
    CGLGetParameter(_glContext, kCGLCPSurfaceOpacity, &opacity);
    [subwindow setOpaque: opacity != 0];
}

// The backend counts who asks for components above 1.0 on a surface; here it is the context. It
// keeps the colours of its surfaces on the main thread, while -update can come from any.
- (void) _updateSubwindowExtendedRange {
    BOOL wants = [[self view] wantsExtendedDynamicRangeOpenGLSurface];

    if (NS_EXTRA(NSOpenGLContext, self)->_subwindow == nil || NS_EXTRA(NSOpenGLContext, self)->_extendedRange == wants)
        return;
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread: _cmd withObject: nil waitUntilDone: NO];
        return;
    }
    NS_EXTRA(NSOpenGLContext, self)->_extendedRange = wants;
    [NS_EXTRA(NSOpenGLContext, self)->_subwindow setWantsExtendedDynamicRangeContent: wants forLayer: self];
}

// A client that swaps through CGLFlushDrawable() directly (not -flushBuffer)
// is presented by the window backend after the swap too: OpenGL posts a
// notification for the window's native handle when it swaps a surface, and
// the subwindow's -flush is what the backend does after a swap. Only backends
// that do something there need it.
static void _swapNotification(CFNotificationCenterRef center, void *observer, CFNotificationName name,
                              const void *object, CFDictionaryRef userInfo) {
    CGSubWindow *subwindow = [(NSOpenGLContext *) observer _presentationSubwindow];
    [subwindow flush];
}

static void _willFirstSwapNotification(CFNotificationCenterRef center, void *observer, CFNotificationName name,
                                       const void *object, CFDictionaryRef userInfo) {
    [[(NSOpenGLContext *) observer _presentationSubwindow] willPresent];
}

- (CGSubWindow *) _presentationSubwindow {
    return NS_EXTRA(NSOpenGLContext, self)->_subwindow;
}

- (CGSubWindow *) _presentationSubwindowForWindow: (NSWindow *) window {
    if (window == nil || NS_EXTRA(NSOpenGLContext, self)->_subwindow == nil)
        return nil;
    if (objc_loadWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_subwindowWindow) != window)
        return nil;
    return NS_EXTRA(NSOpenGLContext, self)->_subwindow;
}

- (void) _startObservingPresentation {
    CGSubWindow *subwindow = NS_EXTRA(NSOpenGLContext, self)->_subwindow;
    if (NS_EXTRA(NSOpenGLContext, self)->_presentObserved || subwindow == nil ||
        [subwindow methodForSelector: @selector(flush)] == [CGSubWindow instanceMethodForSelector: @selector(flush)])
        return;
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), self, _swapNotification,
        kCGLWindowDidSwapNotification, [subwindow nativeWindow], CFNotificationSuspensionBehaviorDeliverImmediately);
    NS_EXTRA(NSOpenGLContext, self)->_presentObserved = YES;
}

- (void) _stopObservingPresentation {
    CGSubWindow *surface = NS_EXTRA(NSOpenGLContext, self)->_subwindow;
    if (surface != nil)
        CFNotificationCenterRemoveObserver(CFNotificationCenterGetLocalCenter(), self,
            kCGLWindowWillFirstSwapNotification, [surface nativeWindow]);
    if (!NS_EXTRA(NSOpenGLContext, self)->_presentObserved)
        return;
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetLocalCenter(), self,
        kCGLWindowDidSwapNotification, [NS_EXTRA(NSOpenGLContext, self)->_subwindow nativeWindow]);
    NS_EXTRA(NSOpenGLContext, self)->_presentObserved = NO;
}

// Makes the view's window the drawable of the CGL context without changing
// which context is current on this thread: a context that the application
// makes current later with CGLSetCurrentContext() (not -makeCurrentContext)
// then draws to and presents on the view, as it does on macOS once -setView:
// has been called.
- (void) _attachDrawable {
    CGLWindowRef window = NS_EXTRA(NSOpenGLContext, self)->_cglWindow;
    if (window == NULL)
        return;
    CGLContextObj previous = CGLGetCurrentContext();
    if (CGLContextMakeCurrentAndAttachToWindow(_glContext, window) == kCGLNoError) {
        [self _setPixelBufferReference: nil];
        if (previous != _glContext)
            CGLSetCurrentContext(previous);
    }
}

- (void) updateViewParameters {
    [self _updateViewParametersAttaching: YES];
}

// -makeCurrentContext attaches the drawable itself, on the calling thread, so
// it does not need the extra attach (which would bind the context to the main
// thread while another thread may be holding it).
- (void) _updateViewParametersForMakeCurrent {
    [self _updateViewParametersAttaching: NO];
}

- (void) _updateViewParametersAttaching: (BOOL) attach {
    NSView *view = [self view];
    NSWindow *window = [view window];
    if (view == nil || window == nil) return;
    NSRect rect = [view convertRect: [view bounds] toView: nil];

    if (NS_EXTRA(NSOpenGLContext, self)->_subwindow == nil) {
        NS_EXTRA(NSOpenGLContext, self)->_subwindow = [[window _createSubWindowWithFrame: rect] retain];
        objc_storeWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_subwindowWindow, window);
        [self _updateSubwindowOpacity];
        NS_EXTRA(NSOpenGLContext, self)->_cglWindow = CGLGetWindowForContext(_glContext, [NS_EXTRA(NSOpenGLContext, self)->_subwindow nativeWindow]);
        // Record the drawable as a surface of the view's window, so that CGLGetSurface() and
        // the window server calls (CGSGetSurfaceBounds()) can find it.
        NS_EXTRA(NSOpenGLContext, self)->_surfaceID = _CGSAddWindowSurface(
            (CGSWindowID) [window windowNumber],
            [NS_EXTRA(NSOpenGLContext, self)->_subwindow nativeWindow], rect.size);
        [self _startObservingPresentation];
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow showAtFirstPresent];
        CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), self, _willFirstSwapNotification,
            kCGLWindowWillFirstSwapNotification, [NS_EXTRA(NSOpenGLContext, self)->_subwindow nativeWindow],
            CFNotificationSuspensionBehaviorDeliverImmediately);
        if (attach)
            [self _attachDrawable];
        [window _restackSubWindows];
    } else {
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow setFrame: rect];
        _CGSSetWindowSurfaceSize(NS_EXTRA(NSOpenGLContext, self)->_surfaceID, rect.size);
    }
    [self _updateSubwindowExtendedRange];

    if ([view isHidden]) {
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow hide];
    } else {
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow show];
    }
}

// A view that has a context attached posts NSViewGlobalFrameDidChangeNotification
// when its frame changes; applications observe it to call -update when the
// view is resized. Plain views do not post it. The notification is queued for
// when the run loop is idle and coalesced per view: on macOS it is posted from
// inside -setFrame:, but a thread that is waiting for this thread (an
// application's drawing thread holding its lock) must not be able to block the
// callout that changed the frame, because a context can be current on one
// thread at a time here and the main thread has to get to its run loop to
// hand its context over (see CGLSetCurrentContext).
- (void) _viewFrameDidChange: (NSNotification *) note {
    NSView *view = [self view];
    if (view == nil)
        return;
    [[NSNotificationQueue defaultQueue]
            enqueueNotification: [NSNotification notificationWithName: NSViewGlobalFrameDidChangeNotification
                                                               object: view]
                   postingStyle: NSPostWhenIdle
                   coalesceMask: NSNotificationCoalescingOnName | NSNotificationCoalescingOnSender
                       forModes: nil];
}

- (void) _startObservingView {
    NSView *view = [self view];
    if (view != nil)
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(_viewFrameDidChange:)
                                                     name: NSViewFrameDidChangeNotification
                                                   object: view];
}

- (void) _stopObservingView {
    [[NSNotificationCenter defaultCenter] removeObserver: self
                                                    name: NSViewFrameDidChangeNotification
                                                  object: nil];
}

- (void) setView: (NSView *) view {
    if ([self view] == view)
        return;

    // Detach before native-window destruction; EGL can defer destroying a
    // drawable that remains current. Keep self alive across the thread release.
    [self retain];
    const BOOL wasCurrent = CGLGetCurrentContext() == _glContext;
    NSOpenGLContext *current = _currentContext();
    if (wasCurrent) {
        if (CGLSetCurrentContext(NULL) != kCGLNoError) { [self release]; return; }
        if (current == self) _setCurrentContext(nil);
    }
    NS_EXTRA(NSOpenGLContext, self)->_hasPrepared = NO;
    NS_EXTRA(NSOpenGLContext, self)->_drawableAttachmentSucceeded = NO;
    [self _stopObservingView];
    objc_storeWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_view, view);
    [self _startObservingView];
    _registerViewContext(self, view != nil);

    [self _stopObservingPresentation];
    if (NS_EXTRA(NSOpenGLContext, self)->_cglWindow != NULL) {
        CGLDestroyWindow(NS_EXTRA(NSOpenGLContext, self)->_cglWindow);
        NS_EXTRA(NSOpenGLContext, self)->_cglWindow = NULL;
    }
    if (NS_EXTRA(NSOpenGLContext, self)->_surfaceID != 0) {
        _CGSRemoveWindowSurface(NS_EXTRA(NSOpenGLContext, self)->_surfaceID);
        NS_EXTRA(NSOpenGLContext, self)->_surfaceID = 0;
    }
    objc_storeWeak((id *) &NS_EXTRA(NSOpenGLContext, self)->_subwindowWindow, nil);
    [NS_EXTRA(NSOpenGLContext, self)->_subwindow release];
    NS_EXTRA(NSOpenGLContext, self)->_subwindow = nil;
    NS_EXTRA(NSOpenGLContext, self)->_extendedRange = NO;

    [self updateViewParameters];
    // Only the drawable changes: a context that was current on this thread stays current.
    if (wasCurrent)
        [self _restoreCurrentContext: current];
    [self release];
}

- (void) _restoreCurrentContext: (NSOpenGLContext *) current {
    CGSubWindow *subwindow = NS_EXTRA(NSOpenGLContext, self)->_subwindow;
    CGLWindowRef window = NS_EXTRA(NSOpenGLContext, self)->_cglWindow;
    // This thread cannot take the drawable of a backend that renders on the main thread only.
    if ([subwindow respondsToSelector: @selector(requiresMainThreadPresentation)] &&
        [subwindow requiresMainThreadPresentation] && ![NSThread isMainThread])
        return;
    if (window != NULL) {
        if (CGLContextMakeCurrentAndAttachToWindow(_glContext, window) == kCGLNoError)
            [self _setPixelBufferReference: nil];
    } else {
        CGLSetCurrentContext(_glContext);
    }
    if (CGLGetCurrentContext() != _glContext)
        return;
    _setCurrentContext(current);
    if (window != NULL)
        [self _applyPendingViewportReset];
}

- (void) makeCurrentContext {
    CGLError error;
    NS_EXTRA(NSOpenGLContext, self)->_drawableAttachmentSucceeded = NO;

    // Viewless contexts have no window geometry to update. In particular,
    // background resource uploads must not wait for a main-thread run loop.
    if (NS_EXTRA(NSOpenGLContext, self)->_subwindow == nil && [self view] != nil) {
        if ([NSThread isMainThread]) {
            [self _updateViewParametersForMakeCurrent];
        } else {
            [self performSelectorOnMainThread: @selector(_updateViewParametersForMakeCurrent)
                                   withObject: nil
                                waitUntilDone: YES];
        }
    }

    if ([NS_EXTRA(NSOpenGLContext, self)->_subwindow respondsToSelector: @selector(requiresMainThreadPresentation)] &&
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow requiresMainThreadPresentation] && ![NSThread isMainThread]) {
        NSLog(@"This window backend requires OpenGL rendering on the main thread");
        return;
    }
    if (NS_EXTRA(NSOpenGLContext, self)->_cglWindow != NULL) {
        if ((error = CGLContextMakeCurrentAndAttachToWindow(
                     _glContext, NS_EXTRA(NSOpenGLContext, self)->_cglWindow)) != kCGLNoError) {
            NSLog(@"CGLSetCurrentContext failed with %d in %s %d", error, __FILE__,
                  __LINE__);
            // A swap-interval error may occur after EGL successfully switched.
            if (CGLGetCurrentContext() == _glContext) _setCurrentContext(self);
            return;
        }
        [self _setPixelBufferReference: nil];
    } else {
        if ((error = CGLSetCurrentContext(_glContext)) != kCGLNoError) {
            NSLog(@"CGLSetCurrentContext without window failed with %d in %s %d", error, __FILE__, __LINE__);
            return;
        }
    }

    _setCurrentContext(self);
    NS_EXTRA(NSOpenGLContext, self)->_drawableAttachmentSucceeded = YES;
    [self _applyPendingViewportReset];

    if (!NS_EXTRA(NSOpenGLContext, self)->_hasPrepared) {
        NS_EXTRA(NSOpenGLContext, self)->_hasPrepared = YES;

        // NSOpenGLContext will call prepareOpenGL on any view, not just
        // NSOpenGLView
        NSView *view = [self view];
        if ([view respondsToSelector: @selector(prepareOpenGL)])
            [view performSelector: @selector(prepareOpenGL)];
    }
}

- (void) _clearCurrentContext {
    CGLError error;

    if ((error = CGLSetCurrentContext(NULL)) != kCGLNoError)
        NSLog(@"CGLSetCurrentContext failed with %d in %s %d", error, __FILE__,
              __LINE__);
}

- (int) currentVirtualScreen {
    GLint screen = -1;
    CGLError error = CGLGetVirtualScreen(_glContext, &screen);
    if (error != kCGLNoError) {
        NSLog(@"CGLGetVirtualScreen failed with %d in %s %d", error, __FILE__,
              __LINE__);
        return 0;
    }
    return (int) screen;
}

- (void) setCurrentVirtualScreen: (int) screen {
    CGLError error = CGLSetVirtualScreen(_glContext, (GLint) screen);
    if (error != kCGLNoError)
        NSLog(@"CGLSetVirtualScreen failed with %d in %s %d", error, __FILE__,
              __LINE__);
}

- (NSOpenGLPixelFormat *) pixelFormat {
    return _pixelFormat;
}

// CGL covers the display with a surface of the size that the display has. The display mode stays as it is.
- (void) setFullScreen {
    if ([self view] == nil && CGLSetFullScreen(_glContext) == kCGLNoError)
        [self _setPixelBufferReference: nil];
}

- (void) setOffScreen: (void *) bytes
                width: (GLsizei) width
               height: (GLsizei) height
             rowbytes: (GLint) rowbytes {
    // The view first: detaching it afterwards would take the new drawable away.
    [self setView: nil];
    if (CGLSetOffScreen(_glContext, width, height, rowbytes, bytes) == kCGLNoError)
        [self _setPixelBufferReference: nil];
}

- (void) setOffscreen: (void *) bytes
                width: (long) width
               height: (long) height
             rowbytes: (long) rowbytes {
    if (width > 0 && width <= INT_MAX && height > 0 && height <= INT_MAX &&
        rowbytes > 0 && rowbytes <= INT_MAX)
        [self setOffScreen: bytes width: (GLsizei) width height: (GLsizei) height rowbytes: (GLint) rowbytes];
}

- (void) setPixelBuffer: (NSOpenGLPixelBuffer *) pixelBuffer
                 cubeMapFace: (unsigned long) cubeMapFace
                  mipMapLevel: (long) mipMapLevel
        currentVirtualScreen: (int) screen
{
    if (cubeMapFace > UINT_MAX || mipMapLevel < 0 || mipMapLevel > INT_MAX)
        return;
    if (CGLSetPBuffer(_glContext, [pixelBuffer CGLPBufferObj], (GLenum) cubeMapFace,
                      (GLint) mipMapLevel, screen) == kCGLNoError) {
        [self _setPixelBufferReference: pixelBuffer];
        [self setView: nil];
    }
}

- (void) _setPixelBufferReference: (NSOpenGLPixelBuffer *) buffer {
    NSOpenGLPixelBuffer *old = NS_EXTRA(NSOpenGLContext, self)->_pixelBuffer;
    NS_EXTRA(NSOpenGLContext, self)->_pixelBuffer = [buffer retain];
    [old release];
}

- (void) setTextureImageToPixelBuffer: (NSOpenGLPixelBuffer *) pixelBuffer
                          colorBuffer: (unsigned long) source
{
    if (source <= UINT_MAX)
        CGLTexImagePBuffer(_glContext, [pixelBuffer CGLPBufferObj], (GLenum) source);
}

- (BOOL) _drawableAttachmentSucceeded {
    return NS_EXTRA(NSOpenGLContext, self)->_drawableAttachmentSucceeded;
}

// Do not create a drawable just to answer a backing-coordinate query.
- (NSSize) _drawablePixelSize {
    return [NS_EXTRA(NSOpenGLContext, self)->_subwindow respondsToSelector: @selector(drawablePixelSize)]
        ? [NS_EXTRA(NSOpenGLContext, self)->_subwindow drawablePixelSize] : NSZeroSize;
}

// QUIRK: when the view the context is attached to has
// wantsBestResolutionOpenGLSurface set (YES by default for programs linked
// against SDK 10.15 or later, see -[NSView wantsBestResolutionOpenGLSurface]),
// -update also sets the current viewport to (0, 0, width, height) of the
// drawable's new pixel size, replacing a viewport the application set with
// glViewport; the scissor box is not changed. The NSOpenGLView.h comment on the
// property only says that glViewport is called before update and reshape for
// such views. Evidence: that header comment (tier 1) and black-box
// observation (tier 2): macOS 26.7.3 x86_64 resets on update when the property
// is YES (its default for a new SDK) and not when it is NO; a binary linked
// against SDK 10.14 resets only if the property is set to YES; Mac OS X
// 10.14.4 (x86_64, i386) resets on update when the property is set to YES, its
// default is NO. It applies to a plain NSView as well as to an NSOpenGLView;
// CGLUpdateContext alone does not reset; the property is read when update is
// called.
// Test: tests/appkit-opengl-update-viewport.m (test_quirk_update_resets_viewport).
//
// The viewport belongs to the GL context, which has to be current on the
// calling thread to change it; a context another thread holds gets the reset
// when a thread next makes it current.
- (void) _resetViewportToDrawable {
    NSView *view = [self view];
    if (view == nil || ![view wantsBestResolutionOpenGLSurface]) return;
    __atomic_store_n(&NS_EXTRA(NSOpenGLContext, self)->_viewportResetPending, 1, __ATOMIC_RELEASE);
    if (CGLGetCurrentContext() == _glContext)
        [self _applyPendingViewportReset];
}

// Sets the viewport of the context current on this thread, if an update asked
// for it since.
- (void) _applyPendingViewportReset {
    if (!__atomic_load_n(&NS_EXTRA(NSOpenGLContext, self)->_viewportResetPending, __ATOMIC_ACQUIRE)) return;
    NSSize pixels = [self _drawablePixelSize];
    // No drawable (yet): nothing to follow; the first bind sets the viewport.
    if (pixels.width < 1 || pixels.height < 1) return;
    if (!__atomic_exchange_n(&NS_EXTRA(NSOpenGLContext, self)->_viewportResetPending, 0, __ATOMIC_ACQ_REL)) return;
    glViewport(0, 0, (GLsizei) pixels.width, (GLsizei) pixels.height);
}

// The view, its window and the native child window belong to the main thread, which changes them at any time, for
// example while the window is resized. So an update from another thread is done there. Nobody waits for it: the main
// thread may be waiting for that thread. Calls made before the main thread gets to it are one update, which uses the
// latest geometry. A context that has no child window yet gets it on the calling thread, which draws into it next.
// Test: tests/appkit-opengl-update-second-thread.m
- (void) update {
    if (![NSThread isMainThread] && NS_EXTRA(NSOpenGLContext, self)->_subwindow != nil) {
        if (!__atomic_exchange_n(&NS_EXTRA(NSOpenGLContext, self)->_updatePending, 1, __ATOMIC_ACQ_REL))
            [self performSelectorOnMainThread: @selector(_updateForOtherThread) withObject: nil waitUntilDone: NO
                                        modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
        return;
    }
    [self updateViewParameters];
    [self _resetViewportToDrawable];
}

- (void) _updateForOtherThread {
    __atomic_exchange_n(&NS_EXTRA(NSOpenGLContext, self)->_updatePending, 0, __ATOMIC_ACQ_REL); // before the geometry is read
    [self _updateViewParametersForMakeCurrent]; // the context may be current on the other thread
    [self _resetViewportToDrawable];
}

- (void) clearDrawable {
    [self setView: nil];
    if (_glContext != NULL)
        CGLClearDrawable(_glContext);
    [self _setPixelBufferReference: nil];
}

- (void) copyAttributesFromContext: (NSOpenGLContext *) context
                          withMask: (unsigned long) mask
{
    if (context == nil)
        return;
    GLbitfield glMask;
    if (mask == (unsigned long) -1) {
        glMask = UINT_MAX;
    } else if (mask > UINT_MAX) {
        NSLog(@"CGLCopyContext mask 0x%lx exceeds GLbitfield range in %s %d",
              mask, __FILE__, __LINE__);
        return;
    } else {
        glMask = (GLbitfield) mask;
    }
    CGLError error = CGLCopyContext([context CGLContextObj], _glContext, glMask);
    if (error != kCGLNoError)
        NSLog(@"CGLCopyContext failed with %d in %s %d", error, __FILE__,
              __LINE__);
}

- (void) createTexture: (unsigned long) identifier
              fromView: (NSView *) view
        internalFormat: (unsigned long) internalFormat
{
    NSUnimplementedMethod();
}

- (void) flushBuffer {
    // A backend that presents on its own thread cannot be swapped from another.
    if ([NS_EXTRA(NSOpenGLContext, self)->_subwindow requiresMainThreadPresentation] && ![NSThread isMainThread])
        return;

    // Pace swaps to the refresh rate of the output the window is on; 0 means unknown.
    CGLSetDrawableRefreshRate(_glContext,
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow respondsToSelector: @selector(refreshMillihertz)]
        ? [NS_EXTRA(NSOpenGLContext, self)->_subwindow refreshMillihertz] : 0);
    // With the notification observer registered CGLFlushDrawable() has already
    // had the subwindow present the frame.
    if (CGLFlushDrawable(_glContext) == kCGLNoError && !NS_EXTRA(NSOpenGLContext, self)->_presentObserved)
        [NS_EXTRA(NSOpenGLContext, self)->_subwindow flush];

    // An update of this thread that the main thread did meanwhile, when the context stays current here.
    if (CGLGetCurrentContext() == _glContext)
        [self _applyPendingViewportReset];
}

@end
