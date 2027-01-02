/* Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

#import "WaylandWindow.h"
#import "WaylandSubWindow.h"
#import "WaylandToplevelIcon.h"
#import "WaylandColor.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import "WaylandRender.h"
#import "../DarlingWindowLevelPolicy.h"
#import "../../CoreGraphics/Wayland.backend/CGSWindowWayland.h"
#import <CoreGraphics/CGSServerSPI.h>
#import <IOSurface/IOSurface.h>
#import "../DarlingWindowPresentation.h"
#import "../NSCGSInputMethod.h"
#import <AppKit/NSApplication.h>
#import <AppKit/NSColorSpace.h>
#import <AppKit/NSScreen.h>
#import <AppKit/NSWindow.h>
#import "../NSWindow-Private.h"
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSGraphics.h>
#import <AppKit/NSBezierPath.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSStringDrawing.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSRunLoop.h>
#import <Onyx2D/O2Context_builtin_FT.h>
#import <Onyx2D/O2Surface.h>
#include <errno.h>
#include <pthread.h>
#include <sys/time.h>
#include <elfcalls.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <limits.h>
#import "WaylandScale.h"
#include <math.h>

// Implemented by NSScreen for both screen outputs and compositor-preferred descriptions. Declared
// here rather than in AppKit's public header because only this backend needs it.
@interface NSScreen (WaylandColorDescription)
+ (NSColorSpace *) _colorSpaceFromDisplayColorInfo: (NSDictionary *) info;
@end

// NSView replaces the user CTM whenever it locks focus. Keep scaling in the
// device transform, alongside Onyx2D's bottom-left to top-left conversion.
@interface WaylandDrawingContext : O2Context_builtin_FT
- (id) initWithSurface: (O2Surface *) surface logicalSize: (NSSize) logicalSize border: (CGFloat) border;
@end

@implementation WaylandDrawingContext
- (id) initWithSurface: (O2Surface *) surface logicalSize: (NSSize) logicalSize border: (CGFloat) border {
    if ((self = [super initWithSurface: surface flipped: NO]) != nil) {
        CGFloat sx = O2SurfaceGetWidth(surface) / logicalSize.width;
        CGFloat sy = O2SurfaceGetHeight(surface) / logicalSize.height;
        _userToDeviceTransform = O2AffineTransformMake(sx, 0, 0, -sy, border * sx,
                                                       O2SurfaceGetHeight(surface) - border * sy);
        O2ContextSetCTM(self, O2AffineTransformIdentity);
    }
    return self;
}
@end

// How long a thread waits for the main thread to take up a call on a window, and then to be done with it, in milliseconds.
enum { kMainThreadPickupLimit = 500, kMainThreadWorkLimit = 2000 };

enum { kCallWaiting, kCallTakenByMain, kCallDone, kCallTakenByCaller };

// A call on a window that another thread hands to the main thread. The target is not retained: either the caller waits for
// the call to be done, or it takes the call over and the request is left with nothing to do.
@interface WaylandMainThreadCall : NSObject {
  @public
    NSInvocation *_invocation;
    int _state;
    pthread_mutex_t _mutex;
    pthread_cond_t _changed;
}
- (void) perform;
@end

// Set when the main thread did not take up a call in time (it waits for the caller, or never runs its run loop), so that
// further calls do not wait for it; cleared when it runs one. Nothing more is queued for it while it has a call to clear.
static int mainThreadAway, callsQueued;

// Waits until the call has left the state given, for at most so long. The mutex is held.
static void waitWhileCallIs(WaylandMainThreadCall *call, int state, int milliseconds) {
    struct timeval now;
    gettimeofday(&now, NULL);
    long long end = (long long) now.tv_sec * 1000 + now.tv_usec / 1000 + milliseconds;
    struct timespec until = {.tv_sec = end / 1000, .tv_nsec = (end % 1000) * 1000000};
    while (call->_state == state)
        if (pthread_cond_timedwait(&call->_changed, &call->_mutex, &until) != 0)
            break;
}

@implementation WaylandMainThreadCall

- (void) setState: (int) state {
    pthread_mutex_lock(&_mutex);
    _state = state;
    pthread_cond_broadcast(&_changed);
    pthread_mutex_unlock(&_mutex);
}

- (void) perform {
    __atomic_store_n(&mainThreadAway, 0, __ATOMIC_RELAXED);
    __sync_fetch_and_sub(&callsQueued, 1);
    pthread_mutex_lock(&_mutex);
    BOOL mine = _state == kCallWaiting;
    if (mine) {
        _state = kCallTakenByMain;
        pthread_cond_broadcast(&_changed);
    }
    pthread_mutex_unlock(&_mutex);
    if (!mine)
        return;
    id target = [[_invocation target] retain];
    @try {
        [_invocation invoke];
    } @finally {
        [target release];
        [self setState: kCallDone];
    }
}

- (void) dealloc {
    [_invocation release];
    pthread_cond_destroy(&_changed);
    pthread_mutex_destroy(&_mutex);
    [super dealloc];
}

@end

// The role of a window and the events of it belong to the main thread, and so does the state kept here, which the run loop
// changes too (a deferred unmap, the display pass, events). What another thread orders, closes or changes of the window is
// therefore done by the main thread, in the order that thread makes its calls, before the call returns. The method may take
// one argument at most. Returns NO when the caller has to do it itself: it is the main thread, or the main thread did not
// take the call up.
static BOOL performOnMainThread(id target, SEL selector, void *argument) {
    if (pthread_main_np() ||
        (__atomic_load_n(&mainThreadAway, __ATOMIC_RELAXED) && __atomic_load_n(&callsQueued, __ATOMIC_RELAXED) > 0))
        return NO;

    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    WaylandMainThreadCall *call = [WaylandMainThreadCall new];
    pthread_mutex_init(&call->_mutex, NULL);
    pthread_cond_init(&call->_changed, NULL);
    // Neither the target nor the argument is retained, see above.
    call->_invocation = [[NSInvocation invocationWithMethodSignature: [target methodSignatureForSelector: selector]] retain];
    [call->_invocation setTarget: target];
    [call->_invocation setSelector: selector];
    if (argument != NULL)
        [call->_invocation setArgument: argument atIndex: 2];
    __sync_fetch_and_add(&callsQueued, 1);
    [call performSelectorOnMainThread: @selector(perform)
                           withObject: nil
                        waitUntilDone: NO
                                modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];

    pthread_mutex_lock(&call->_mutex);
    if (!__atomic_load_n(&mainThreadAway, __ATOMIC_RELAXED))
        waitWhileCallIs(call, kCallWaiting, kMainThreadPickupLimit);
    BOOL byMain = call->_state != kCallWaiting;
    if (byMain)
        waitWhileCallIs(call, kCallTakenByMain, kMainThreadWorkLimit);
    else {
        call->_state = kCallTakenByCaller;
        __atomic_store_n(&mainThreadAway, 1, __ATOMIC_RELAXED);
    }
    pthread_mutex_unlock(&call->_mutex);
    [call release];
    [pool drain];
    return byMain;
}

@implementation WaylandWindow

static void WaylandWindowToplevelEvent(CGSWindow *window, const CGSToplevelEvent *event, void *info);

static const CGFloat WaylandTitleHeight = 28;
static const CGFloat WaylandBorder = 6;

static void sendRequest(struct wl_proxy *proxy, uint32_t opcode, uint32_t flags) {
    union wl_argument args[1] = {{.o = NULL}};
    WaylandMarshal(proxy, opcode, NULL, flags, args);
}

- (instancetype) initWithDelegate: (NSWindow *) delegate {
    if ((self = [super init]) == nil)
        return nil;

    _delegate = delegate;
    _level = [delegate level];
    _styleMask = [delegate styleMask];
    // Until NSWindow says what the window shows of a title bar, a titled window has a standard one.
    _titlebarKind = (_styleMask & NSWindowStyleMaskTitled) ? kCGSToplevelTitlebarStandard : kCGSToplevelTitlebarNone;
    _backingType = (CGSBackingStoreType) [delegate backingType];
    _isOpaque = [delegate isOpaque];
    _hasShadow = [delegate hasShadow];
    _deviceDictionary = [NSMutableDictionary new];
    _surfaceOutputs = [NSMutableSet new];
    _bufferScale = 1; _renderScale120 = 120;
    _pendingDamage = CGRectNull;
    _display = [(WaylandDisplay *) [NSDisplay currentDisplay] retain];
    _subwindows = [NSMutableArray new];
    _requestedOrder = [NSMutableArray new];

    _frame = [delegate frame];
    _frame.size.width = MAX(_frame.size.width, 1.0);
    _frame.size.height = MAX(_frame.size.height, 1.0);

    [self getFrameScale: &_bufferScale render: &_renderScale120];

    // The window system's window: its id is this window's number.
    CGSToplevelAttributes attributes = {
        .frame = NSRectToCGRect(_frame),
        .unmanaged = NO,
        .translucent = YES,
    };
    _cgsWindow = [_CGSNewToplevelWindow(&attributes) retain];
    if (_cgsWindow == nil) {
        NSLog(@"Wayland backend: CoreGraphics has no window to make for this window");
        [self release];
        return nil;
    }
    [_cgsWindow setToplevelEventProc: WaylandWindowToplevelEvent info: self];
    [(CGSWindowWayland *) _cgsWindow setSurfaceCommitObserver: (id<CGSWaylandSurfaceCommitObserver>) self];

    [_display windowCreated: self];
    return self;
}

// The window's number is the id of its CoreGraphics window.
- (NSInteger) _assignedWindowNumber {
    return _cgsWindow != nil ? (NSInteger) [_cgsWindow windowId] : 0;
}

- (void) dealloc {
    [self invalidate];
    [self destroySurface];
    // CoreGraphics destroys the window system's window, with the surface.
    [(CGSWindowWayland *) _cgsWindow setSurfaceCommitObserver: nil];
    [_cgsWindow setToplevelEventProc: NULL info: NULL];
    [_inputMethod invalidate];
    [_inputMethod release];
    _inputMethod = nil;
    if (_cgsWindow != nil)
        CGSReleaseWindow(CGSMainConnectionID(), [_cgsWindow windowId]);
    [_cgsWindow release];
    [_subsurfaceOwner release];
    [_subwindows release];
    [_requestedOrder release];
    [_display release];
    [_deviceDictionary release];
    [_surfaceOutputs release];
    [_title release];
    [_sessionName release];
    [_preferredColorSpace release];
    [super dealloc];
}

- (void) resetBackingTracking {
    _pendingDamage = CGRectNull;
    _pendingDamageFull = NO;
    _decorationsDirty = NO;
    _presentedCurrentContext = NO;
}

- (void) invalidate {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    // Like X11Window, this can run several times.
    if (_invalidated) return;
    _invalidated = YES;
    [_cgsWindow setToplevelHeldBack: NO];
    [self dropCGContext];
    [self resetBackingTracking];
    [_cgsWindow discardPresentedBacking];

    [_delegate platformWindowDidInvalidateCGContext: self];
    _delegate = nil;

    [self unmap];
    [_inputMethod invalidate];
    [_inputMethod release];
    _inputMethod = nil;
    if (_display != nil) {
        [_display windowDestroyed: self];
        // Children retain this window until their EGL surfaces are released.
        // Keep the native parent surface/display alive for that whole lifetime.
    }
}

// The window uses the window system's input method, which CoreGraphics runs, for the text of its first responder; what
// it composes comes back as toplevel events (see -toplevelEvent:).
- (void) updateInputMethodSpot {
    if (_inputMethod == nil) {
        if (_cgsWindow == nil || _invalidated || ![NSCGSInputMethod available])
            return;
        _inputMethod = [[NSCGSInputMethod alloc] initWithPlatformWindow: self cgsWindow: _cgsWindow];
    }
    [_inputMethod firstResponderChanged];
}

- (void) setDelegate: (id) delegate {
    _delegate = delegate;
}

- (id) delegate {
    return _delegate;
}

- (void) syncDelegateProperties {
    // An alpha value set before the platform window existed.
    if (_delegate != nil)
        [self setAlphaValue: [_delegate alphaValue]];
    if ([_delegate ignoresMouseEvents] != _ignoresMouse || [_delegate _takesMouseWhereDrawn] != _mouseWhereDrawn) {
        [self updateIgnoresMouse];
        // Another thread has asked the main thread for the commit (see -updateIgnoresMouse).
        if (_surfaceCommitted && [NSThread isMainThread])
            [self commitSurface];
    } else if (![NSThread isMainThread]) {
        [self askMainThread: @selector(mouseCallOfOtherThread) pending: &_mouseCallPending];
    }
}

// On another thread. The main thread is asked once, however many calls there are until it comes to it.
- (void) askMainThread: (SEL) selector pending: (int *) pending {
    if (!__atomic_exchange_n(pending, 1, __ATOMIC_ACQ_REL))
        [self performSelectorOnMainThread: selector
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

// The main thread can be in the middle of an earlier call, or of a commit, and tell the window system window something
// older after another thread did. So it says once more what counts now, also when that seems to be the same.
- (void) mouseCallOfOtherThread {
    __atomic_exchange_n(&_mouseCallPending, 0, __ATOMIC_ACQ_REL); // before the state is read: a later call asks again
    if (_delegate == nil)
        return;
    [self updateIgnoresMouse];
    // A frame that was drawn while the window was opaque in between told nothing.
    if (_mouseWhereDrawn && [_subwindows count] > 0)
        [self scheduleSubwindowRedraw];
    if (_surfaceCommitted)
        [self commitSurface];
}

// The pointer goes to what is below a window that ignores the mouse. A tool tip leaves it with its parent.
- (void) updateIgnoresMouse {
    _ignoresMouse = [_delegate ignoresMouseEvents];
    [_cgsWindow setToplevelIgnoresMouseEvents: _ignoresMouse || (_popup != NULL && [self isTooltip])];
    if (![NSThread isMainThread]) {
        [self askMainThread: @selector(mouseCallOfOtherThread) pending: &_mouseCallPending];
        return;
    }
    if (_mouseWhereDrawn == [_delegate _takesMouseWhereDrawn])
        return;
    _mouseWhereDrawn = !_mouseWhereDrawn;
    [_cgsWindow setToplevelTakesMouseWhereDrawn: _mouseWhereDrawn];
    // The subwindows tell what they draw with their next frame.
    if (_mouseWhereDrawn && [_subwindows count] > 0)
        [self scheduleSubwindowRedraw];
}

- (BOOL) takesMouseWhereDrawn {
    return _mouseWhereDrawn;
}

// Before a commit of the window's surface, whose state the rectangles are part of. They belong to the main thread, which
// commits once more after another one did.
- (void) updateDrawnRects {
    if (!_mouseWhereDrawn || ![NSThread isMainThread])
        return;
    NSMutableData *rects = [NSMutableData data];
    for (NSValue *value in _subwindows)
        [(WaylandSubWindow *) [value pointerValue] appendDrawnRectsTo: rects];
    [_cgsWindow setToplevelDrawnRects: [rects bytes] count: [rects length] / sizeof(CGSDrawnRect)];
}

- (void) commitDrawnRects {
    __atomic_exchange_n(&_drawnRectsPending, 0, __ATOMIC_ACQ_REL); // before the state is read
    if (_surfaceCommitted)
        [self commitSurface];
}

- (struct wl_proxy *) surface {
    return _surface;
}

- (struct wl_proxy *) toplevel {
    return _toplevel;
}

- (struct wl_proxy *) ensureSurface {
    if (!_surface && !_invalidated) {
        // The wl_surface is the window system window's; this window listens to what it says of the outputs.
        _surface = (struct wl_proxy *) [_cgsWindow nativeWindow];
        if (_surface != NULL) {
            // Fails when the surface already has the dispatcher (CoreGraphics kept the surface because it could not make a
            // new one, see -prepareSurfaceForRole:); the owner is set either way.
            WL.wl_proxy_add_dispatcher(_surface, ELFCALLS_STRIP(WaylandDispatch), (void *) (uintptr_t) WaylandObjectSurface, self);
            WL.wl_proxy_set_user_data(_surface, self);
        }
        // The window system window makes the fractional-scale and viewport objects of the surface, which it also shows the
        // backing through; asking for the preferred scale makes them.
        [_cgsWindow toplevelPreferredScale120];
        WaylandColorManager *color = [_display colorManager];
        if (color != nil && _surfaceFeedback == NULL)
            _surfaceFeedback = [color newSurfaceFeedbackForSurface: _surface];
        [[_display renderManager] observeSurface: _surface];
        [self updateSurfaceColorIfNeeded];
        [self updateContentType];
        [self updateShortcutsInhibitor];
    }
    return _surface;
}

// The color space of the content the window draws, or sRGB when neither the window nor a screen
// reports one (a display the compositor has not described yet).
- (NSColorSpace *) contentColorSpace {
    NSColorSpace *space = [_delegate respondsToSelector: @selector(colorSpace)]
                          ? [_delegate colorSpace] : nil;
    if (space == nil)
        space = _preferredColorSpace;
    if (space == nil)
        space = [[NSScreen screens] count] > 0 ? [[NSScreen mainScreen] colorSpace] : nil;
    return space != nil ? space : [NSColorSpace sRGBColorSpace];
}

- (void) updateSurfaceColor {
    if (_surface == NULL)
        return;
    WaylandColorManager *color = [_display colorManager];
    if (color == nil)
        return;
    if (_colorSurface == NULL)
        _colorSurface = [color newColorSurfaceForSurface: _surface];
    if (_representationSurface == NULL)
        _representationSurface = [color newRepresentationSurfaceForSurface: _surface];
    CGColorSpaceRef space = [[self contentColorSpace] CGColorSpace];
    if (space == NULL)
        return;
    NSDictionary *preferred = _surfaceFeedback != NULL
                              ? [color preferredInfoForFeedback: _surfaceFeedback] : nil;
    WaylandColorHDRMetadata metadata = [color hdrMetadataForColorInfo: preferred space: space];
    [color setColorSpace: space
         renderingIntent: WP_COLOR_RENDER_INTENT_PERCEPTUAL
              hdrMetadata: &metadata
                onSurface: _colorSurface];
}

// The compositor's preferred image description for this surface changed. Use it for content whose
// color space the application has not chosen, and pass its HDR metadata with the next description.
- (void) preferredColorInfoChanged {
    if (_invalidated)
        return;
    WaylandColorManager *color = [_display colorManager];
    NSDictionary *info = _surfaceFeedback != NULL
                         ? [color preferredInfoForFeedback: _surfaceFeedback] : nil;
    NSColorSpace *preferred = [NSScreen _colorSpaceFromDisplayColorInfo: info];
    [_preferredColorSpace release];
    _preferredColorSpace = [preferred retain];
    [self updateSurfaceColor];
    // The subwindows use the parent's preference when their own feedback has none.
    for (NSValue *value in _subwindows)
        [(WaylandSubWindow *) [value pointerValue] colorManagerAvailable];
    [_display flush];
}

- (BOOL) preferredSubwindowColorInfoChangedForFeedback: (struct wl_proxy *) feedback {
    for (NSValue *value in _subwindows) {
        WaylandSubWindow *child = (WaylandSubWindow *) [value pointerValue];
        if ([child preferredColorInfoChangedForFeedback: feedback])
            return YES;
    }
    return NO;
}

- (void) updateSurfaceColorIfNeeded {
    WaylandColorManager *color = [_display colorManager];
    if (_surface == NULL || color == nil)
        return;
    if ([color hasColorGlobals])
        [self updateSurfaceColor];
}

- (void) colorSpaceChanged {
    [self updateSurfaceColor];
    [_display flush];
}

- (void) colorManagerAvailable {
    if (_surface != NULL && _surfaceFeedback == NULL) {
        WaylandColorManager *color = [_display colorManager];
        _surfaceFeedback = [color newSurfaceFeedbackForSurface: _surface];
    }
    [self updateSurfaceColorIfNeeded];
    for (NSValue *value in _subwindows)
        [(WaylandSubWindow *) [value pointerValue] colorManagerAvailable];
}

- (void) renderGlobalsAvailable {
    if (_surface != NULL)
        [[_display renderManager] observeSurface: _surface];
}

// The window's opacity is the window system window's (alpha-modifier-v1 where the compositor has it).
- (void) updateAlphaModifier {
    double alpha = _delegate != nil ? (double) [_delegate alphaValue] : 1.0;
    [_cgsWindow setToplevelAlpha: alpha];
}

- (void) sessionManagerAvailable {
    if (_mapped && _toplevel != NULL && _toplevelSession == NULL)
        [self joinSessionBeforeCommit];
}

- (NSString *) ensureSessionToplevelName {
    if (_sessionName == nil)
        _sessionName = [[NSString stringWithFormat: @"darling-%@",
                         [[NSProcessInfo processInfo] globallyUniqueString]] copy];
    return _sessionName;
}

- (void) setSessionToplevelName: (NSString *) name restoring: (BOOL) restoring {
    if ([name length] == 0)
        return;
    if (_toplevelSession != NULL && ![name isEqualToString: _sessionName]) {
        union wl_argument args[1] = {{.s = [name UTF8String]}};
        WaylandMarshal(_toplevelSession, WP_TOPLEVEL_SESSION_RENAME, NULL, 0, args);
    }
    [name retain];
    [_sessionName release];
    _sessionName = name;
    _restoringSessionToplevel = restoring;
}

- (BOOL) isRestoringSessionToplevel {
    return _restoringSessionToplevel;
}

- (BOOL) hasCommittedSurface {
    return _surfaceCommitted;
}

// Commits the state of a window that shows content (its decorations, its icon, its content type): the window system window
// sends the commit, as it sends the frames.
- (void) commitSurface {
    if (_surface == NULL)
        return;
    [_cgsWindow commitToplevelStateChanges];
    _surfaceCommitted = YES;
}

- (struct wl_proxy *) surfaceFeedback {
    return _surfaceFeedback;
}

- (struct wl_proxy *) toplevelSession {
    return _toplevelSession;
}

- (void) setToplevelSession: (struct wl_proxy *) proxy {
    _toplevelSession = proxy;
}

- (void) joinSessionBeforeCommit {
    [_display joinSessionForToplevel: self];
}

// The surface with the objects that are tied to it. The role objects must be gone first.
- (void) destroySurface {
    WaylandColorManager *color = [_display colorManager];
    [color destroyColorSurface: _colorSurface];
    [color destroyRepresentationSurface: _representationSurface];
    [color destroySurfaceFeedback: _surfaceFeedback];
    _colorSurface = _representationSurface = _surfaceFeedback = NULL;
    if (_idleInhibitor != NULL)
        sendRequest(_idleInhibitor, ZWP_IDLE_INHIBITOR_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    _idleInhibitor = NULL;
    if (_shortcutsInhibitor != NULL)
        sendRequest(_shortcutsInhibitor, ZWP_KEYBOARD_SHORTCUTS_INHIBITOR_DESTROY,
                    WL_MARSHAL_FLAG_DESTROY);
    _shortcutsInhibitor = NULL;
    if (_contentType != NULL)
        sendRequest(_contentType, WP_CONTENT_TYPE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    _contentType = NULL;
    _contentTypeValue = WP_CONTENT_TYPE_NONE;
    if (_toplevelSession != NULL)
        sendRequest(_toplevelSession, WP_TOPLEVEL_SESSION_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    _toplevelSession = NULL;
    if (_dialog != NULL)
        sendRequest(_dialog, XDG_DIALOG_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    _dialog = NULL;
    _dialogModal = NO;
    // The surface is the window system window's: it is destroyed with that window, or when it makes another (which also
    // ends its fractional-scale and viewport objects).
    [[_display renderManager] destroySurface: _surface];
    // The wl_surface is CoreGraphics', and can outlive this window (it is destroyed with its window system
    // window): events already queued for it (wl_surface.enter and .leave) must not reach a freed window.
    if (_surface != NULL)
        WL.wl_proxy_set_user_data(_surface, NULL);
    _surface = NULL;
    _surfaceCommitted = NO;
}

// The core protocol makes the role of a wl_surface permanent for its lifetime, and xdg_toplevel and
// xdg_popup are different roles, so a surface that was a toplevel cannot be given a popup role
// (or the other way round) once its role objects are gone: a strict compositor ends the connection
// with a protocol error. -unmap keeps the surface so that the subsurfaces of EGL and Metal children
// stay attached to it, which is right while the role stays the same. When the window is about to
// be shown with the other role, the surface is replaced instead, and the children move to the new
// one. So is a layer surface for another output: KWin (6.3.6) does not tell a surface that had one already the
// preferred scale of the new output. Returns whether it was replaced.
- (BOOL) prepareSurfaceForRole: (WaylandSurfaceRole) role {
    if (_surface == NULL || _surfaceRole == WaylandSurfaceRoleNone ||
        (_surfaceRole == role && !(role == WaylandSurfaceRoleLayer && ![self isMenuBar] &&
                                   [(CGSWindowWayland *) _cgsWindow placedLayerSurfaceLeftOutput])))
        return NO;
    for (NSValue *value in _subwindows)
        [(WaylandSubWindow *) [value pointerValue] parentSurfaceWillBeReplaced];
    [self destroySurface];
    CGSToplevelAttributes attributes = {.frame = NSRectToCGRect(_frame), .unmanaged = NO, .translucent = YES};
    if ([_cgsWindow recreateToplevelWithAttributes: &attributes] != kCGSErrorSuccess)
        NSLog(@"Wayland backend: CoreGraphics cannot make a new surface for a window");
    _surfaceRole = WaylandSurfaceRoleNone;
    return YES;
}

- (WaylandDisplay *) waylandDisplay { return _display; }
- (BOOL) isInvalidated { return _invalidated; }
- (void) addSubwindow: (WaylandSubWindow *) child {
    [_subwindows addObject: [NSValue valueWithPointer: child]];
}
- (void) removeSubwindow: (WaylandSubWindow *) child {
    [_subwindows removeObject: [NSValue valueWithPointer: child]];
    [_requestedOrder removeObject: [NSValue valueWithPointer: child]];
}
- (void) stackSubwindows {
    struct wl_proxy *below = _surface;
    for (NSValue *value in _subwindows) {
        WaylandSubWindow *child = [value pointerValue];
        if ([child presentedSurface]) {
            [child placeAboveSurface: below];
            below = [child presentedSurface];
        }
        below = [child stackMetalSurfacesAbove: below];
    }
}
// The order last given to -orderSubWindows:, the lowest first, as on the X11 backend. A subwindow that was left out of it
// (an OpenGL context detached from its view, still retained by someone) is not listed.
- (NSArray *) orderedSubWindows {
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [_requestedOrder count]];
    for (NSValue *value in _requestedOrder)
        [result addObject: (WaylandSubWindow *) [value pointerValue]];
    return result;
}
// Subwindows are added in the order of their creation. One that is not in the given list stays above those that are.
// Test: tests/appkit-layer-backed-subview-order.m
- (void) orderSubWindows: (NSArray *) subwindows {
    NSMutableArray *ordered = [NSMutableArray arrayWithCapacity: [_subwindows count]];
    for (CGSubWindow *child in subwindows) {
        NSValue *value = [NSValue valueWithPointer: child];
        if ([_subwindows containsObject: value])
            [ordered addObject: value];
    }
    [_requestedOrder setArray: ordered];
    for (NSValue *value in _subwindows)
        if (![ordered containsObject: value])
            [ordered addObject: value];
    if ([ordered isEqualToArray: _subwindows])
        return;
    [_subwindows setArray: ordered];
    if (_mapped && !_invalidated) {
        [self commitParentSurface: [self ensureSurface]];
        [_display flush];
    }
}
// Drain any subwindow whose off-thread swap left a pending flush or unset viewport crop
// before committing the parent surface.
- (void) preparePendingSubwindowsFlushingStackIfNeeded: (BOOL) restack {
    BOOL anyFlushed = NO;
    for (NSValue *value in [[_subwindows copy] autorelease]) {
        WaylandSubWindow *child = [value pointerValue];
        if ([child flushPendingBeforeParentCommit])
            anyFlushed = YES;
        [child cropBeforeParentCommitOfSize: [_cgsWindow presentedBackingLogicalSize]];
    }
    if (restack && anyFlushed)
        [self stackSubwindows];
}
- (void) completeSubwindowsAfterParentCommit {
    for (NSValue *value in _subwindows)
        [(WaylandSubWindow *) [value pointerValue] parentSurfaceCommitted];
}
- (id) willCommitParentSurface {
    [self preparePendingSubwindowsFlushingStackIfNeeded: YES];
    [self updateDrawnRects];
    return nil;
}
- (void) didCommitParentSurface: (id) token {
    [self completeSubwindowsAfterParentCommit];
}
- (void) commitParentSurfaceAgain {
    __atomic_exchange_n(&_parentCommitPending, 0, __ATOMIC_ACQ_REL); // before the commit: a later one asks again
    [self commitParentSurface: _surface];
    [_display flush];
}
- (void) commitParentSurface: (struct wl_proxy *) parentSurface {
    if (!parentSurface)
        return;
    [self preparePendingSubwindowsFlushingStackIfNeeded: NO];
    [self stackSubwindows];
    [self updateDrawnRects];
    // Not in the middle of a frame that another thread presents.
    // Test: tests/appkit-wayland-layer-commit-thread.m
    if (![(CGSWindowWayland *) _cgsWindow commitPendingState])
        [self askMainThread: @selector(commitParentSurfaceAgain) pending: &_parentCommitPending];
    [self completeSubwindowsAfterParentCommit];
    if (_mouseWhereDrawn && ![NSThread isMainThread])
        [self askMainThread: @selector(commitDrawnRects) pending: &_drawnRectsPending];
}
- (void) updateSubwindows {
    for (NSValue *value in _subwindows)
        [(WaylandSubWindow *) [value pointerValue] updateGeometry];
}

- (void) scheduleSubwindowRedraw {
    _subwindowRedrawNeeded = YES;
    if (_subwindowRedrawPending) return;
    _subwindowRedrawPending = YES;
    [_display performAfterDispatchTarget: self action: @selector(subwindowRedrawDeferred) object: nil other: nil];
}

- (void) subwindowRedrawDeferred {
    _subwindowRedrawPending = NO;
    if (!_mapped || _invalidated || !_delegate) return;
    _subwindowRedrawNeeded = NO;
    [_delegate display];
}

- (BOOL) isMapped {
    return _mapped;
}

// A window with alphaValue 0 is ordered in and can be the key window, but nothing of it may be
// seen or hit. The protocol has no per-surface opacity, and a toplevel without a visible buffer
// would still get a tile, a tab or a title bar from the compositor, so such a window is not given
// a role at all: it stays a surface that is never shown, and the keyboard focus the compositor
// gives to the application's other windows reaches it through the key window (see
// -[WaylandDisplay postKeyEventForKeycode:pressed:repeat:]).
- (BOOL) isFullyTransparent {
    return _fullyTransparent;
}

// Whether the application asked for this window to become the key window and the activation now
// arriving is the answer to that; reading it clears the request.
- (BOOL) takeKeyRequest {
    BOOL requested = _keyRequested;
    _keyRequested = NO;
    return requested;
}

// Mapped, or ordered in but kept unmapped because it is fully transparent. Such a window counts as
// on screen for the window order (and so for the choice of the next key window), as on X11 where
// it is mapped with no opacity.
// The keyboard focus is in another client. A window the compositor does not hold active can still be
// active for AppKit, because a window that is never shown is reported active when it is made key.
- (BOOL) isActivatedByCompositor {
    return _activated;
}

- (void) keyboardFocusLeft {
    NSWindow *delegate = _delegate;
    // Another client has the focus: the activation this window asked for is not coming.
    _keyRequested = NO;
    if (delegate != nil && !_activated && [delegate _isActive])
        [delegate platformWindowDeactivated: self checkForAppDeactivation: NO];
}

// Whether the window is shown and the focus it is about to have has not reached the application: it was asked to become
// the key window and the compositor has not activated it yet, or the compositor activated it and the report to the
// NSWindow is still queued. The report runs from a block of the display, so a resign that another window's
// deactivation scheduled on the run loop can run first and finds the window inactive.
- (BOOL) awaitsActivation {
    return _shouldBeMapped && !_invalidated &&
           (_pendingActivationReports > 0 || (_keyRequested && !_activated));
}

// The compositor activated the window, or it is the key window of a window that is never shown: it comes first in the
// order of the windows.
- (void) activatedInWindowSystem {
    [_cgsWindow orderToplevelAbove: nil];
}

- (BOOL) isOrderedIn {
    return _mapped || ((_fullyTransparent || _mapDeferred) && _shouldBeMapped && !_invalidated);
}

// A window that is ordered in but not mapped (fully transparent, or held back while the application cannot take the
// focus) is not given to the compositor, but counts as ordered in for the window order, which the window system window
// keeps (see -[CGSWindow setToplevelHeldBack:]).
- (void) syncHeldBack {
    [_cgsWindow setToplevelHeldBack: !_mapped && [self isOrderedIn]];
}

- (BOOL) isMapDeferred {
    return _mapDeferred && _shouldBeMapped && !_invalidated;
}

// Mapping a toplevel makes compositors give it the keyboard focus (nothing in xdg-shell lets a client
// say that a window is shown without taking it), but an application that is not active does not take
// the focus by ordering a window in. Such a window stays unmapped until the application is active
// (the display maps it then) or is asked to activate; modal windows and sheets are shown, as the
// application cannot continue without them.
- (BOOL) mapWouldTakeFocusFromOthers {
    // A layer surface without keyboard interactivity takes no focus.
    if ([self wantsLayerSurface])
        return NO;
    if ([NSApp _mayTakeInputFocus] || [_display mappingForActivation])
        return NO;
    NSWindow *window = _delegate;
    if ([window isSheet] || window == [NSApp modalWindow])
        return NO;
    return YES;
}

- (BOOL) isPopup { return _popup != NULL; }
- (BOOL) isTooltip {
    return [_delegate isKindOfClass: NSClassFromString(@"NSToolTipWindow")];
}
- (BOOL) isGenericPopup { return _genericPopup; }
- (WaylandWindow *) popupParent { return _popupParent; }
- (uint32_t) popupGrabSerial { return _popupGrabSerial; }
- (struct wl_proxy *) xdgSurface { return _xdgSurface; }
- (struct wl_proxy *) layerSurface { return _layerSurface; }

- (BOOL) isMenuBar {
    return [_delegate isKindOfClass: NSClassFromString(@"NSMenuBarWindow")];
}

// When the compositor offers wlr-layer-shell, the menu bar window is a layer surface along the top of the screen, and a
// window above the windows of other applications is one at its frame; otherwise they are ordinary borderless toplevels,
// which the compositor places.
- (BOOL) wantsLayerSurface {
    if (_display->_layerShell == NULL)
        return NO;
    if ([self isMenuBar])
        return YES;
    // CoreGraphics makes a window a layer surface from version 4 on (see -[CGSWindowWayland wantedUIRole]).
    return WL.wl_proxy_get_version(_display->_layerShell) >= 4 &&
           [_delegate respondsToSelector: @selector(_floatsAboveApplications)] &&
           [(NSWindow *) _delegate _floatsAboveApplications] && ![self belongsToShownWindow];
}

// A pop-up window (a menu or completion list drawn by a toolkit) is placed next to something in a window that is shown.
// The user may have moved that window, which a client is not told, so the pop-up is placed relative to it, as a popup.
// Not so a window that says it is on every space or stays put, or that covers a screen: its place is one on the screen.
- (BOOL) belongsToShownWindow {
    NSWindow *window = _delegate;
    if (_staysLayerSurface || ![self wantsPopupRole] || [window parentWindow] != nil)
        return NO;
    if ([window collectionBehavior] & (NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary))
        return NO;
    for (NSScreen *screen in [NSScreen screens])
        if (NSContainsRect(_frame, [screen frame]))
            return NO;
    return [_display popupParentForGenericPopup: self] != nil;
}

// Another application's fullscreen window is in a space of its own, where a window is shown that joins all spaces or is
// allowed with fullscreen windows.
- (BOOL) isShownAboveFullscreen {
    NSWindow *window = _delegate;
    for (; window != nil; window = [window parentWindow])
        if ([window collectionBehavior] &
            (NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary))
            return YES;
    return NO;
}

- (BOOL) getPlacedOrigin: (CGPoint *) origin {
    return [(CGSWindowWayland *) _cgsWindow getPlacedLayerOrigin: origin];
}

// See -[NSWindow _isNonactivatingPanel]: such a panel has the keyboard while the focus of the other surfaces, and with it
// the activation of the application, stays where it is.
- (BOOL) takesKeyboardWithoutActivating {
    return ![self isMenuBar] && [self wantsLayerSurface];
}

- (void) keyboardFocusOnSurface: (BOOL) focused {
    _keyboardWanted = _keyboardOffered = 0;
    if (_layerSurface == NULL || [self isMenuBar])
        return;
    _pendingActivated = focused;
    if (_configured)
        [self scheduleConfigureApply];
}

- (NSInteger) layerRank {
    // Above every level.
    return (NSInteger) _level + ([self isShownAboveFullscreen] ? (NSInteger) 1 << 30 : 0);
}

#pragma mark - Mapping

// Whether AppKit considers this window a pop-up (see -[NSWindow _windowPresentation]).
- (BOOL) wantsPopupRole {
    return [_delegate respondsToSelector: @selector(_windowPresentation)] &&
           [(NSWindow *) _delegate _windowPresentation] == DarlingWindowPresentationPopup;
}

- (void) ensureMapped {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    if (!_mapped && !_invalidated && ![self isMenuBar] && [self wantsLayerSurface])
        [_display orderLayerWindow: self above: YES other: nil];
    else
        [self ensureMappedUnsynced];
    [self syncHeldBack];
}

// Whether the keyboard is with this window. What AppKit knows can be old, and to ask for the keyboard then would take it
// from another client in the middle of the user's typing, so the compositor is asked.
- (BOOL) hasKeyboard {
    BOOL key = [(NSWindow *) _delegate isKeyWindow];
    if (!_mapped || !(_pendingActivated || _keyRequested || key))
        return NO;
    struct wl_proxy *focus = [_display askKeyboardFocus];
    return focus != NULL && (focus == [self surface] || [NSApp keyWindow] == _delegate);
}

static BOOL isRecent(uint64_t since) {
    return since != 0 && clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - since < 2 * NSEC_PER_SEC;
}

- (void) pressed {
    if (_layerSurface == NULL || [self isMenuBar] || _pendingActivated)
        return;
    _keyboardOffered = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    // The program may say that the window is key only once it has handled the press.
    [_display performAfterRunLoopPassTarget: self action: @selector(takeOfferedKeyboard) object: nil other: nil];
}

- (void) takeOfferedKeyboard {
    if (_layerSurface != NULL && !_pendingActivated && isRecent(_keyboardOffered) && [(NSWindow *) _delegate isKeyWindow])
        [_cgsWindow requestToplevelKeyboardFocus];
}

- (BOOL) raiseWithKeyboard {
    if (_layerSurface == NULL || ![self hasKeyboard])
        return NO;
    [_cgsWindow requestToplevelKeyboardFocus];
    return YES;
}

// The surface goes away for another one, which gets the keyboard if this one has it.
- (void) unmapForAnotherSurface {
    BOOL keyRequested = _keyRequested;
    uint64_t wanted = [self hasKeyboard] ? clock_gettime_nsec_np(CLOCK_UPTIME_RAW) : _keyboardWanted;
    uint64_t offered = _keyboardOffered;
    [self unmapUnsynced];
    _keyRequested = keyRequested;
    _keyboardWanted = wanted;
    _keyboardOffered = offered;
}

// Shown anew: as another kind of surface, or above the surfaces shown since. That is no new window to take the focus.
- (void) mapAgain {
    _staysLayerSurface = _layerSurface != NULL;
    [self unmapForAnotherSurface];
    _remappingForRole = YES;
    [self ensureMappedUnsynced];
    _remappingForRole = _staysLayerSurface = NO;
    [self syncHeldBack];
}

- (void) ensureMappedUnsynced {
    if (_unmapPending && !_invalidated) {
        // Ordered out and in again within one pass of the run loop: nothing changed for the window, but its level or
        // collection behavior may have, and layer surfaces were ordered without it.
        _unmapPending = NO;
        _shouldBeMapped = YES;
        [self updateLayerRole];
        return;
    }
    if (_mapped || _invalidated)
        return;
    _shouldBeMapped = YES;
    _popupDismissed = NO;
    // The window may have been given its alpha before it had a platform window.
    if (_delegate != nil)
        _fullyTransparent = [_delegate alphaValue] <= 0;
    if (_fullyTransparent)
        return;
    // A client cannot position a toplevel, so a tool tip without a mapped
    // parent stays unmapped rather than being centred by the compositor.
    BOOL tooltip = [self isTooltip];
    WaylandWindow *tooltipParent = tooltip ? [_display popupParentForWindow: self] : nil;
    if (tooltip && (tooltipParent == nil || !tooltipParent->_configured))
        return;
    BOOL menu = [_delegate isKindOfClass: NSClassFromString(@"NSMenuWindow")] ||
                [_delegate isKindOfClass: NSClassFromString(@"NSPopUpWindow")];
    // A pop-up window that is neither a menu nor a tool tip (see DarlingWindowPresentation.h) is a
    // popup of the window it belongs to, so that the compositor places it where AppKit put it,
    // keeps it out of the task bar and does not give it the keyboard focus. Without a window to
    // belong to it stays an ordinary window.
    // The menu bar as a layer surface belongs to no window: as a popup of the key window it would go away with it.
    BOOL genericPopup = !tooltip && !menu && ![self wantsLayerSurface] && [self wantsPopupRole];
    WaylandWindow *parent = tooltip ? tooltipParent : menu ? [_display popupParentForWindow: self]
                          : genericPopup ? [_display popupParentForGenericPopup: self] : nil;
    _genericPopup = genericPopup && parent != nil;
    // A menu or child window ordered in before its parent has contents is mapped when it has
    // (-[WaylandDisplay mapPopupsWaitingForParent]), as a popup of that parent: a compositor may never configure a
    // popup that was made before its parent was mapped (Sway does not).
    _popupWaitingForParent = parent != nil &&
                             (!parent->_configured || ![(CGSWindowWayland *) parent->_cgsWindow hasContentsOnSurface]);
    if (_popupWaitingForParent)
        return;
    if (parent == nil && !tooltip && !menu && !_remappingForRole && [self mapWouldTakeFocusFromOthers]) {
        _mapDeferred = YES;
        return;
    }
    _mapDeferred = NO;
    _surfaceGeneration++;
    _configureUpdatePending = NO;
    // A window that macOS defines as belonging to another window is shown attached to it, at the offset it asked for,
    // when the compositor gives a client no way to place toplevels.
    WaylandWindow *owner = (parent == nil && !tooltip && !menu && ![self wantsLayerSurface]) ? [self ownerForAttachment] : nil;
    // WaylandDecorations (org.darlinghq.AppKit) or DARLING_WAYLAND_DECORATIONS set to
    // "client" draw the frame in the client even when the compositor offers to do it.
    char decorations[16] = "";
    const char *fromEnvironment = getenv("DARLING_WAYLAND_DECORATIONS");
    if (fromEnvironment != NULL)
        strlcpy(decorations, fromEnvironment, sizeof(decorations));
    else
        WaylandCopyPreference("WaylandDecorations", decorations, sizeof(decorations));
    BOOL forceClient = strcmp(decorations, "client") == 0;
    _pendingClientDecorated = _display->_decorationManager == NULL || forceClient || owner != nil;

    BOOL layerRole = [self wantsLayerSurface];
    _mappedAboveFullscreen = layerRole && [self isShownAboveFullscreen];
    WaylandSurfaceRole wantedRole = layerRole ? WaylandSurfaceRoleLayer
                                  : parent != nil ? WaylandSurfaceRolePopup
                                  : owner != nil ? WaylandSurfaceRoleSubsurface : WaylandSurfaceRoleToplevel;
    BOOL surfaceRenewed = [self prepareSurfaceForRole: wantedRole];
    [self ensureSurface];

    // What the window is, for the window system window that makes the role.
    CGSToplevelHints hints = {
        .kind = layerRole ? ([self isMenuBar] ? kCGSToplevelKindDock : kCGSToplevelKindPlaced)
                          : parent == nil ? kCGSToplevelKindNormal
                          : tooltip ? kCGSToplevelKindTooltip
                          : menu ? kCGSToplevelKindDropdownMenu : kCGSToplevelKindPopupMenu,
        .transientFor = parent != nil ? parent->_cgsWindow : owner != nil ? owner->_cgsWindow : nil,
        .owned = owner != nil,
        .ownedRect = owner != nil ? [self surfaceRectForAttachmentTo: owner] : CGRectNull,
        .aboveFullscreen = _mappedAboveFullscreen,
        .acceptsKeyboardInput = layerRole && ![self isMenuBar] &&
                                ([_delegate canBecomeKeyWindow] || [(NSWindow *) _delegate isKeyWindow]),
    };
    [_cgsWindow setToplevelHints: &hints];
    [self syncCGFrame];
    _surfaceRole = wantedRole;
    if (owner != nil) {
        [_subsurfaceOwner release];
        _subsurfaceOwner = [owner retain];
    }
    _decorationForcedClient = forceClient;
    if (parent != nil) {
        _popupParent = [parent retain];
        // A pop-up window of the application ends when the application orders it out; the compositor dismissing it
        // with a click elsewhere would leave the application showing it, as it would for a tool tip.
        _popupGrabSerial = (tooltip || _genericPopup) ? 0 : [_display popupGrabSerialForParent: _popupParent];
        [(CGSWindowWayland *) _cgsWindow setToplevelPopupGrabSerial: _popupGrabSerial];
    }
    // The window system window makes the role and the window system's objects of it, then tells -toplevelEvent:
    // (kCGSToplevelEventWillShow) before it commits the surface for the first time.
    [_cgsWindow orderWindow: kCGSOrderIn relativeTo: nil];
    _surfaceCommitted = YES;
    if (layerRole && ![self isMenuBar]) {
        [_display layerWindowMapped: self];
        // The new surface does not have the keyboard even if the one before had it, and neither has a window that was made
        // key a moment ago without a surface (it fades in). One that was made key longer ago does not take the keyboard
        // from where the user has gone on meanwhile.
        if (isRecent(_keyboardWanted) || (isRecent(_keyboardOffered) && [(NSWindow *) _delegate isKeyWindow]))
            [_cgsWindow requestToplevelKeyboardFocus];
    }
    _pendingWidth = _pendingHeight = 0;
    _pendingActivated = NO;
    _pendingFullscreen = NO;
    _mapped = YES;
    [self updateIdleInhibitor];
    [self scheduleScaleUpdate];
    if (_subwindowRedrawNeeded) [self scheduleSubwindowRedraw];
    _configured = NO;
    // A window that is not mapped takes no configure; the size the application set before it is mapped is the one the first
    // configure of the role answers, so no older state is left to guard against.
    _appSizeUncommitted = NO;
    // What the window drew before it was mapped is shown with its first frame.
    if (_context == nil) {
        _backingNeedsOwnPresent = YES;
        [self schedulePresentWithoutFlush];
    }
    [self presentBacking];
    if (surfaceRenewed) {
        for (NSValue *value in _subwindows)
            [(WaylandSubWindow *) [value pointerValue] parentSurfaceReplaced];
        if ([_subwindows count] > 0) [self scheduleSubwindowRedraw];
    }
    [_display flush];
}

// The window's whole surface once it is attached to its owner: the frame with the frame the client draws around it, in the same
// space as the frame.
// Whether this window is a sheet and `owner` the window it hangs from.
- (BOOL) isSheetOf: (WaylandWindow *) owner {
    return owner != nil && [_delegate respondsToSelector: @selector(isSheet)] && [(NSWindow *) _delegate isSheet] &&
           owner == [[(NSWindow *) _delegate sheetParent] _platformWindow];
}

// Where the surface of the window is when it is attached to `owner`: a sheet hanging from its window has no frame.
- (CGRect) surfaceRectForAttachmentTo: (WaylandWindow *) owner {
    NSRect frame = _frame;
    if (![self isSheetOf: owner] && [self hasTitlebar] && ![self wantsChromeless])
        frame = NSMakeRect(frame.origin.x - WaylandBorder, frame.origin.y - WaylandBorder,
                           frame.size.width + 2 * WaylandBorder, frame.size.height + 2 * WaylandBorder + WaylandTitleHeight);
    return NSRectToCGRect(frame);
}

// The window this one belongs to in the sense of macOS (a child window, a sheet, a drawer, a floating panel: the
// windows updateLevelParent relates to another one), when the compositor leaves a client no way to place a toplevel and
// the window can therefore only be placed relative to that window. Nil for the other windows and compositors.
- (WaylandWindow *) ownerForAttachment {
    BOOL auxiliary = [_delegate respondsToSelector: @selector(_windowPresentation)] &&
                     [(NSWindow *) _delegate _windowPresentation] != DarlingWindowPresentationApplication;
    if (DarlingWindowRoleForLevel(_level) != DarlingWindowRoleTransient && !auxiliary)
        return nil;
    for (WaylandWindow *candidate in [_display levelParentCandidatesForWindow: self]) {
        if ([(CGSWindowWayland *) _cgsWindow canShowAsSubsurfaceOf: candidate->_cgsWindow
                                                      surfaceRect: [self surfaceRectForAttachmentTo: candidate]] &&
            ![self mustBeInFrontOfAWindowOver: candidate])
            return candidate;
    }
    return nil;
}

// What is attached to a window is behind every toplevel that is in front of that window. That is the order of a child
// window or a sheet and the window it belongs to, but not of another window: it is shown in front of the windows of its
// level and below. (A modal alert over a modal panel, which is the key window but too small for the alert, would
// otherwise be attached to the document window behind the panel.)
- (BOOL) mustBeInFrontOfAWindowOver: (WaylandWindow *) owner {
    if (owner == [[_delegate parentWindow] _platformWindow] || owner == [[_delegate sheetParent] _platformWindow])
        return NO;
    for (NSNumber *number in [_display orderedWindowNumbers]) {
        WaylandWindow *window = (WaylandWindow *) [WaylandWindow windowWithWindowNumber: [number integerValue]];
        if (window == owner)
            break;
        if (window != self && [window isKindOfClass: [WaylandWindow class]] && [window isMapped] &&
            window->_toplevel != NULL && window->_level <= _level)
            return YES;
    }
    return NO;
}

// A toplevel that is not an application window (see DarlingWindowPresentation.h) is left out of the
// application's window list on macOS. xdg-shell cannot say that, and a client cannot relate a window
// to another client's window, so a window with nothing of its own application to belong to would be
// listed. KDE's plasma-shell protocol, which KDE's client libraries use for this, can. Without it
// (other compositors) the window is only related to its parent, as before.
- (void) updateTaskbarPresence {
    if (_toplevel == NULL)
        return;
    BOOL skip = [_delegate respondsToSelector: @selector(_windowPresentation)] &&
                [(NSWindow *) _delegate _windowPresentation] != DarlingWindowPresentationApplication;
    // The window system window owns the plasma surface, which also carries where the window is.
    [(CGSWindowWayland *) _cgsWindow setToplevelSkipsTaskbar: skip];
}

// Gives the toplevel the application icon the compositor shows for it (xdg-toplevel-icon); the request is
// double-buffered, so a window that is already showing content commits for it to take effect.
- (void) updateToplevelIcon {
    if (_toplevel == NULL || _display->_toplevelIcons == nil)
        return;
    if ([_display->_toplevelIcons applyToToplevel: _toplevel hadIcon: &_toplevelIconSet] && _mapped && _configured) {
        [self commitSurface];
        [_display flush];
    }
}

// The window's presentation can change while it is mapped (its collection behavior).
- (void) presentationChanged {
    [self updateLayerRole];
    if (!_mapped || _toplevel == NULL)
        return;
    [self updateTaskbarPresence];
    [self updateDialogForToplevel];
    [_display flush];
}

// What decides whether a window is a layer surface, and which, can change while it is mapped (its level, its collection
// behavior). For a window that was ordered out it matters when it is ordered in again.
- (void) updateLayerRole {
    if (!_mapped || _unmapPending || [self isMenuBar])
        return;
    _staysLayerSurface = _layerSurface != NULL;
    // A window that gets a layer surface, or one in another layer, is mapped anew by the ordering.
    if ([self wantsLayerSurface] && (_layerSurface == NULL || [self isShownAboveFullscreen] != _mappedAboveFullscreen))
        [self unmapForAnotherSurface];
    if ([self wantsLayerSurface])
        [_display orderLayerWindow: self above: YES other: nil];
    else if (_layerSurface != NULL)
        [self mapAgain];
    _staysLayerSurface = NO;
}

- (void) updateApplicationMenu {
    // The window system's window tells the compositor (KDE's appmenu protocol) while it is a toplevel and the compositor
    // has the protocol; both are ASCII: a unique bus name and an object path.
    [_cgsWindow setToplevelApplicationMenuServiceName: [_display applicationMenuServiceName]
                                           objectPath: [_display applicationMenuObjectPath]];
}

// Unmapping an xdg surface requires a new configure sequence before it can be
// shown again, so the role objects are destroyed and created again on show.
- (BOOL) isPopupWaitingForParent { return _popupWaitingForParent && !_popupDismissed; }
- (void) allowDismissedPopup { _popupDismissed = NO; }

// Hidden with its parent, which stays ordered in: shown again after the parent's next first configure
// (-[WaylandDisplay mapPopupsWaitingForParent]).
- (void) waitForParent {
    if (_mapped || _invalidated)
        return;
    _shouldBeMapped = YES;
    _popupWaitingForParent = YES;
    [self syncHeldBack];
}

- (void) unmap {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    [self unmapUnsynced];
    [self syncHeldBack];
}

- (void) unmapUnsynced {
    _unmapPending = NO;
    _shouldBeMapped = NO;
    _mapDeferred = NO;
    _popupWaitingForParent = NO;
    _popupDismissed = NO;
    _keyRequested = NO;
    _pendingActivationReports = 0;
    _keyboardWanted = _keyboardOffered = 0;
    if (!_mapped)
        return;

    [_display unmapPopupsForParent: self];

    if (_subsurfaceOwner != nil) {
        [_subsurfaceOwner release];
        _subsurfaceOwner = nil;
    }
    if (_popup != NULL) {
        _popup = NULL;
        [_popupParent release];
        _popupParent = nil;
        _popupGrabSerial = 0;
        _genericPopup = NO;
    }
    // The window system window destroys the role and hides the surface's content. It keeps the wl_surface across
    // hide/show: EGL child surfaces keep their native-window identity, and the NULL buffer unmaps the entire subtree.
    [_cgsWindow orderWindow: kCGSOrderOut relativeTo: nil];
    _surfaceCommitted = YES;
    _toplevel = _xdgSurface = _layerSurface = NULL;
    [_surfaceOutputs removeAllObjects];
    _enteredOutput = NO;

    _mapped = NO;
    [self updateIdleInhibitor];
    _configureUpdatePending = NO;
    _configured = NO;
    // The compositor moves the focus away from a window that is unmapped without telling the client,
    // so the window tells its application, which stops being active when another window of it is
    // still shown and none has the focus (as the X11 backend learns from the focus-out event). That
    // the focus went elsewhere is not known: the application whose last window is unmapped stays
    // active, as on macOS, until a window system event shows another client has the focus.
    BOOL wasActivated = _activated;
    _activated = NO;
    _presentedCurrentContext = NO;
    if (wasActivated && _clientDecorated) {
        _decorationsDirty = YES;
        _pendingDamageFull = YES;
    }
    if (wasActivated) {
        [_display performAfterDispatchTarget: self action: @selector(deactivationDeferred) object: nil other: nil];
    }
    // The tracker survives hiding: _frame keeps the fullscreen size, so the size
    // from before fullscreen would be lost if the next map saved it again.
    _pendingFullscreen = _fullscreenRecheckPending = NO;
    _pendingMaximized = _pendingTiled = _pendingResizing = NO;
    _refusedSize = _refusedAgainst = NSZeroSize;
    _appSizeUncommitted = NO;
    _fullscreenReported = NO;
    _maximized = NO;
    _unmaximizedSize = NSZeroSize;
    [self updateShortcutsInhibitor];
    [self updateContentType];
    [_display windowUnmapped: self];
    [_display flush];
}

- (void) showWindowWithoutActivation {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    if (!_shouldBeMapped)
        _keyboardOffered = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    [self ensureMapped];
}

- (void) showWindowForAppActivation: (NSRect) frame {
    [self ensureMapped];
}

- (void) hideWindowForAppDeactivation: (NSRect) frame {
}

// Ordering a window out and in again within one pass of the run loop is invisible on macOS: the window
// stays where it is and keeps the focus. Toolkits do it for each pass of a frame loop. Here unmapping a
// toplevel destroys its role, and mapping it creates a new one that the compositor places and focuses
// anew, so the unmap waits for the end of the pass and is dropped if the window is ordered in by then.
// Windows that are not application toplevels (pop-ups, the menu bar, windows never shown) unmap at once.
- (void) hideWindow {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    if (!_mapped || (_toplevel == NULL && (_layerSurface == NULL || [self isMenuBar])) || _popup != NULL) {
        [self unmap];
        return;
    }
    if (_unmapPending)
        return;
    _unmapPending = YES;
    _shouldBeMapped = NO;
    _keyRequested = NO;
    [self syncHeldBack];
    [_display performAfterRunLoopPassTarget: self action: @selector(unmapIfPending) object: nil other: nil];
}

- (void) deactivationDeferred {
    NSWindow *delegate = _delegate;
    if (_invalidated || _activated || delegate == nil || ![delegate _isActive])
        return;
    [delegate platformWindowDeactivated: self checkForAppDeactivation: NO];
}

- (BOOL) isUnmapPending {
    return _unmapPending;
}

- (void) unmapIfPending {
    if (_unmapPending)
        [self unmap];
}

- (void) sheetOrderFrontFromFrame: (NSRect) frame
                      aboveWindow: (CGWindow *) aboveWindow
{
    [self setFrame: frame];
    [self ensureMapped];
}

- (void) sheetOrderOutToFrame: (NSRect) frame {
    [self unmap];
}

- (void) mapOrderedAbove: (BOOL) above other: (WaylandWindow *) other {
    if (!_shouldBeMapped)
        _keyboardOffered = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (_unmapPending)
        [self ensureMapped];
    if (_invalidated || [self isMenuBar] || ![self wantsLayerSurface]) {
        // A popup keeps its parent for as long as it is mapped: one attached to another window since is shown anew.
        id parent = [[_delegate parentWindow] _platformWindow];
        if (_mapped && _genericPopup && parent != _popupParent && [parent isKindOfClass: [WaylandWindow class]])
            [self mapAgain];
        [self ensureMapped];
        return;
    }
    [_display orderLayerWindow: self above: above other: other];
    [self syncHeldBack];
}

// Clients can't restack or focus toplevels; the compositor decides the stacking. Ordering next to another window of
// the application is kept in the order the process knows of its windows (-[NSApplication orderedWindows] and
// +[NSWindow windowNumbersWithOptions:] list that order), as on the other backends.
- (void) placeAboveWindow: (NSInteger) otherNumber {
    if (performOnMainThread(self, _cmd, &otherNumber))
        return;
    WaylandWindow *other = otherNumber != 0 ? (WaylandWindow *) [WaylandWindow windowWithWindowNumber: otherNumber] : nil;
    [self mapOrderedAbove: YES other: other];
    if ([other isKindOfClass: [WaylandWindow class]] && other != self)
        [_cgsWindow orderToplevelAbove: other->_cgsWindow];
}

- (void) placeBelowWindow: (NSInteger) otherNumber {
    if (performOnMainThread(self, _cmd, &otherNumber))
        return;
    WaylandWindow *other = otherNumber != 0 ? (WaylandWindow *) [WaylandWindow windowWithWindowNumber: otherNumber] : nil;
    [self mapOrderedAbove: NO other: other];
    if ([other isKindOfClass: [WaylandWindow class]] && other != self)
        [_cgsWindow orderToplevelBelow: other->_cgsWindow];
}

// Reports to the NSWindow that this window is the compositor's focus (or the key window of a window
// that is never shown). The NSWindow decides whether that makes it key.
- (void) reportActivationDisplayingIfNeeded: (BOOL) displayIfNeeded {
    // The text input focus follows the keyboard focus: what the first responder takes is told before it arrives.
    [self updateInputMethodSpot];
    _reportingActivation = YES;
    [_delegate platformWindowActivated: self displayIfNeeded: displayIfNeeded];
    _reportingActivation = NO;
}

- (void) makeKey {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    // -[NSWindow becomeKeyWindow] asks for this while it answers an activation.
    if (_reportingActivation)
        return;
    _keyRequested = YES;
    [self ensureMapped];
    if (!_mapped || !_configured)
        _keyboardWanted = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    // A window attached to its owner has the keys by the owner's keyboard focus: the window system window hands them to it
    // and reports its activation. Any other window takes them back.
    if (_subsurfaceOwner != nil && _mapped) {
        [(CGSWindowWayland *) _cgsWindow takeKeyboardAsSubsurfaceWindow: YES];
        return;
    }
    [(CGSWindowWayland *) _cgsWindow takeKeyboardAsSubsurfaceWindow: NO];
    // Within the active application the key window is the application's choice: it changes at once, and key events go
    // to it from whichever surface has the keyboard. The compositor is asked to activate the surface, which it may refuse.
    if (_mapped && !_fullyTransparent && [NSApp isActive] && !_CGSNativeConnectionAnotherClientIsActivated()) {
        if (!_activated)
            [_cgsWindow requestToplevelKeyboardFocus];
        [_display windowActivated: self];
        [self reportActivationDisplayingIfNeeded: NO];
        return;
    }
    // Without the compositor's focus a window that is shown waits for it. A window that already has
    // it (it was ordered in and focused without becoming key) or that is never shown, so never gets
    // it, is reported as activated now.
    if (_layerSurface != NULL && !_activated && ![self isMenuBar])
        [_cgsWindow requestToplevelKeyboardFocus];
    if (!_fullyTransparent && !_activated)
        return;
    [_display performAfterDispatchTarget: self action: @selector(activationDeferred) object: nil other: nil];
}

- (void) activationDeferred {
    NSWindow *delegate = _delegate;
    // A window that was ordered out since must not become key now.
    if (_invalidated || !_shouldBeMapped || delegate == nil || [delegate isKeyWindow])
        return;
    if (!_fullyTransparent && !_activated)
        return;
    [_display windowActivated: self];
    [self reportActivationDisplayingIfNeeded: NO];
}

- (void) makeMain {
}

- (void) captureEvents {
}

// The window system window asks the compositor to minimize the window, and keeps the state xdg-shell does not tell, and
// asks for the activation that shows the window again (see -[CGSWindow miniaturizeToplevel]).
- (void) miniaturize {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    [_cgsWindow miniaturizeToplevel];
}

- (void) deminiaturize {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    [_cgsWindow deminiaturizeToplevel];
    [self ensureMapped];
}

// Whether the compositor advertised that it minimizes windows.
- (BOOL) compositorMinimizes {
    return [(CGSWindowWayland *) _cgsWindow compositorMinimizes];
}

- (BOOL) isMiniaturized {
    return [_cgsWindow toplevelIsMiniaturized];
}

// What xdg-shell offers of occlusion is the suspended state, sent by compositors that stop repainting a
// toplevel they do not show (version 6 of xdg_wm_base). A compositor that never sends it leaves the
// window seen whenever it is mapped.
- (BOOL) isOccluded {
    return _mapped && [_cgsWindow toplevelIsOccluded];
}

- (void) flashWindow {
}

#pragma mark - Properties

- (NSUInteger) styleMask {
    return _styleMask;
}

// Whether the window has a title bar (see -setTitlebarKind:).
- (BOOL) hasTitlebar {
    // A sheet hangs from its window without a title bar, as on macOS, when it can be attached to it (see
    // -ownerForAttachment). As a toplevel it is at a place of the compositor's choosing, where a bare rectangle looks
    // like a glitch: it is presented as a dialog related to its window (see -updateLevelParent) with a frame.
    if ([_delegate respondsToSelector: @selector(isSheet)] && [(NSWindow *) _delegate isSheet])
        return ![self isSheetOf: _subsurfaceOwner];
    return _titlebarKind != kCGSToplevelTitlebarNone;
}

// A window that shows nothing of a title bar of its own (see NSWindow) leaves nothing for the
// platform to draw as a title bar: the application draws its own header. Such a window gets no
// frame, neither from the compositor nor from the client-side fallback.
- (BOOL) wantsChromeless {
    return _titlebarKind == kCGSToplevelTitlebarHidden;
}

// Whether this window should draw the client-side frame, given what the compositor asked for.
- (BOOL) wantsClientDecoration {
    return (_toplevel != NULL || _subsurfaceOwner != nil) && [self hasTitlebar] && ![self wantsChromeless] &&
            _pendingClientDecorated && !_pendingFullscreen;
}

// What the window shows of a title bar is the window system's window's to carry out: the compositor draws the frame, unless
// the frame is the client's own choice (a chromeless window declares client-side decorations explicitly because
// compositors differ on the default for a window that says nothing).
- (void) updateDecorationMode {
    if (_toplevel == NULL)
        return;
    int kind = [self hasTitlebar] ? (_titlebarKind == kCGSToplevelTitlebarHidden ? kCGSToplevelTitlebarHidden
                                                                                 : kCGSToplevelTitlebarStandard)
                                  : kCGSToplevelTitlebarNone;
    [_cgsWindow setToplevelPrefersClientDecoration: _decorationForcedClient];
    [_cgsWindow setToplevelTitlebarKind: kind];
}

- (void) setTitlebarKind: (int) kind {
    if (performOnMainThread(self, _cmd, &kind))
        return;
    _titlebarKind = kind;
    [self updateDecorationsForStyleMask: _styleMask];
}

- (void) setDarkFrame: (BOOL) dark {
    if (_darkFrame == dark)
        return;
    _darkFrame = dark;
    [_cgsWindow setToplevelDarkFrame: dark];
    if (_clientDecorated) {
        _decorationsDirty = YES;
        _pendingDamageFull = YES;
        [self flushBuffer];
    }
}

// Called when the style mask or the title bar kind of a window change, and when it is shown. On a mapped window
// the mode is updated and the client-side frame switched on or off right away, keeping the content size.
- (void) updateDecorationsForStyleMask: (NSUInteger) mask {
    if (performOnMainThread(self, _cmd, &mask))
        return;
    BOOL maskChanged = _styleMask != mask;
    _styleMask = mask;
    if (maskChanged && _clientDecorated) {
        _decorationsDirty = YES;
        _pendingDamageFull = YES;
    }
    if (_toplevel == NULL)
        return;
    [self updateDecorationMode];
    [self updateClientDecorationLayout];
    // A compositor that was asked which side draws the frame answers with a configure, which applies the new mode
    // (see -applyConfigure); until then the mode it reported last is not what the window will have.
    if (!_configured || [_cgsWindow toplevelAwaitsDecorationAnswer] ||
        [self wantsClientDecoration] == _clientDecorated) {
        [_display flush];
        return;
    }
    if (!_pendingMaximized && !_pendingFullscreen) {
        BOOL framed = [self wantsClientDecoration];
        _pendingWidth = (int32_t) ceil(_frame.size.width) + (framed ? 2 * WaylandBorder : 0);
        _pendingHeight = (int32_t) ceil(_frame.size.height) + (framed ? 2 * WaylandBorder + WaylandTitleHeight : 0);
    }
    [self applyConfigure];
    [_display flush];
}

- (void) setStyleMask: (NSUInteger) mask {
    if (performOnMainThread(self, _cmd, &mask))
        return;
    [self updateDecorationsForStyleMask: mask];
    [self updateSizeLimits];
    [self updateFullscreen];
}

#pragma mark - Fullscreen

// Whether the window should be fullscreen, and on which output (NULL: the
// compositor chooses; always NULL for a window that asked through the style mask).
- (BOOL) wantsFullscreenOn: (struct wl_proxy **) output {
    *output = NULL;
    if (_popup != NULL || _popupParent != nil)
        return NO;
    WaylandFullscreenOutput outputs[32];
    struct wl_proxy *proxies[32];
    size_t count = [_display fullscreenOutputs: outputs proxies: proxies max: 32
                                       entered: _surfaceOutputs];
    WaylandFullscreenWindow window = {
        .fullScreenStyle = (_styleMask & NSWindowStyleMaskFullScreen) != 0,
        .titled = (_styleMask & NSWindowStyleMaskTitled) != 0,
        .canBecomeKey = [_delegate canBecomeKeyWindow],
        .popupOrMenu = [_delegate isKindOfClass: NSClassFromString(@"NSMenuWindow")] ||
                       [_delegate isKindOfClass: NSClassFromString(@"NSPopUpWindow")],
        .width = WaylandFullscreenRound(_frame.size.width),
        .height = WaylandFullscreenRound(_frame.size.height),
    };
    int target;
    BOOL wanted = WaylandFullscreenDecide(&window, outputs, count, &target);
    if (target >= 0)
        *output = proxies[target];
    return wanted;
}

// Asks the compositor to enter or leave fullscreen when the answer changed.
- (void) updateFullscreen {
    if (_toplevel == NULL)
        return;
    struct wl_proxy *output;
    BOOL wanted = [self wantsFullscreenOn: &output];
    if (wanted == [_cgsWindow toplevelFullscreenRequested])
        return;
    _fullscreenBeforeShown = wanted && !_configured;
    // The window system window asks the compositor, and holds the drawing back until the compositor has answered (see
    // -toplevelFullscreenSettling).
    [(CGSWindowWayland *) _cgsWindow setToplevelFullscreen: wanted onOutput: output force: NO];
}

- (void) outputsChanged {
    if (_layerSurface != NULL && ![self isMenuBar])
        [_cgsWindow setToplevelFrame: NSRectToCGRect(_frame)];
    // The compositor closed the layer surface with its output (see -layerDismissedDeferred:).
    if ([self isMapDeferred] && [self wantsLayerSurface])
        [self ensureMapped];
    if (_toplevel == NULL)
        return;
    _fullscreenRecheckPending = YES;
    [_display performAfterDispatchTarget: self
                                  action: @selector(recheckFullscreenIfGeneration:)
                                  object: [NSNumber numberWithUnsignedInteger: _surfaceGeneration]
                                   other: nil];
}

- (void) recheckFullscreenIfGeneration: (NSNumber *) generation {
    if (_surfaceGeneration == [generation unsignedIntegerValue])
        [self recheckFullscreen];
}

// A configure that is still queued carries the size the compositor chose for
// the new output layout; applyConfigure runs this once it has applied it.
- (void) recheckFullscreen {
    if (!_fullscreenRecheckPending || _configureUpdatePending)
        return;
    _fullscreenRecheckPending = NO;
    [self updateFullscreen];
}

- (void) setLevel: (int) value {
    if (performOnMainThread(self, _cmd, &value))
        return;
    if (value != _level) {
        _level = value;
        [self updateLayerRole];
    }
    [self updateLevelParent];
    [self updateDialogForToplevel];
}

// xdg-shell cannot stack a window above arbitrary windows, but it can keep a
// window in front of another toplevel of the application: a window whose level is
// above the normal one but below the main menu's (floating panels, modal panels,
// utility windows) is made transient for the key window, so it stays in front of
// the window the user works in. Higher levels need a layering protocol that
// xdg-shell does not have and stay ordinary windows (see DarlingWindowLevelPolicy.h).
- (void) updateLevelParent {
    if (_toplevel == NULL)
        return;

    // A window of a raised level, and any window that is not an application window (a panel, a child window, a window that
    // cannot become main: see DarlingWindowPresentation.h), is related to the window it belongs to, which keeps it in front
    // of that window and out of the task bar. The window system window refuses a parent that would make the window its own
    // ancestor, and then the next candidate is tried.
    BOOL auxiliary = [_delegate respondsToSelector: @selector(_windowPresentation)] &&
                     [(NSWindow *) _delegate _windowPresentation] != DarlingWindowPresentationApplication;
    if (DarlingWindowRoleForLevel(_level) == DarlingWindowRoleTransient || auxiliary) {
        CGSWindow *current = [_cgsWindow toplevelParent];
        for (WaylandWindow *candidate in [_display levelParentCandidatesForWindow: self]) {
            if (candidate->_cgsWindow == current)
                return;
            if ([_cgsWindow setToplevelParent: candidate->_cgsWindow] == kCGSErrorSuccess)
                return;
        }
        // The application's windows may all be the Window Manager's (a Carbon program that runs an Open panel): the panel
        // is in front of them, as it is on macOS, so it belongs to one of them.
        if ([_cgsWindow setToplevelParentToWindowManagerWindow] == kCGSErrorSuccess)
            return;
    }
    [_cgsWindow setToplevelParent: nil];
}

// Sheets and windows in an application modal session are the dialogs AppKit has. xdg-shell can relate
// a toplevel to its parent but cannot say that it is a dialog, so xdg-dialog-v1 tells the compositor.
- (BOOL) isDialogToplevel {
    NSWindow *window = _delegate;
    if (window == nil)
        return NO;
    return ([window respondsToSelector: @selector(isSheet)] && [window isSheet]) ||
           window == [NSApp modalWindow];
}

- (void) updateDialogForToplevel {
    // The window of the modal session; a sheet is modal to its own document only, so it is not one here.
    if (_toplevel != NULL)
        [_cgsWindow setToplevelModal: _delegate != nil && _delegate == [NSApp modalWindow]];
    BOOL dialog = _toplevel != NULL && [self isDialogToplevel] &&
                  _display->_dialogManager != NULL && [_cgsWindow toplevelParent] != nil;
    if (!dialog) {
        if (_dialog != NULL) {
            sendRequest(_dialog, XDG_DIALOG_DESTROY, WL_MARSHAL_FLAG_DESTROY);
            _dialog = NULL;
            _dialogModal = NO;
        }
        return;
    }
    if (_dialog == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _toplevel}};
        _dialog = WaylandCreateObject(_display->_dialogManager, XDG_WM_DIALOG_GET_XDG_DIALOG,
                                      &xdg_dialog_v1_interface, args, 0, nil);
        if (_dialog == NULL)
            return;
        _dialogModal = NO;
    }
    // A sheet is modal to its parent; the same is true of a window in an application modal session.
    // The client still filters events for the parent (AppKit does that), so this is only a hint.
    if (!_dialogModal) {
        sendRequest(_dialog, XDG_DIALOG_SET_MODAL, 0);
        _dialogModal = YES;
    }
}

- (void) dialogManagerAvailable {
    [self updateDialogForToplevel];
}

// The tag is configuration data, so it uses the untranslated process name. The description is what a
// user sees, so it uses the localized window title. Both are sent before the first surface commit when
// the manager is available; a title change updates the description in place.
- (void) updateToplevelTags {
    if (_toplevel == NULL || _display->_toplevelTagManager == NULL)
        return;
    NSString *process = [[NSProcessInfo processInfo] processName];
    const char *tag = [process UTF8String];
    if (tag == NULL)
        tag = "window";
    union wl_argument args[2] = {{.o = (struct wl_object *) _toplevel}, {.s = tag}};
    WaylandMarshal(_display->_toplevelTagManager,
                   XDG_TOPLEVEL_TAG_MANAGER_SET_TOPLEVEL_TAG, NULL, 0, args);
    const char *description = [_title UTF8String];
    if (description == NULL || *description == '\0')
        description = tag;
    args[1].s = description;
    WaylandMarshal(_display->_toplevelTagManager,
                   XDG_TOPLEVEL_TAG_MANAGER_SET_TOPLEVEL_DESCRIPTION, NULL, 0, args);
}

// The display stays awake for a window only while the process holds a power assertion that prevents display
// sleep (kIOPMAssertPreventUserIdleDisplaySleep), which is what macOS does; the compositor only takes
// an inhibitor made for a surface. The inhibitor is only useful while the surface is mapped and visible:
// a compositor ignores it when the surface is unmapped or occluded, so it is dropped as soon as either
// happens.
- (void) updateIdleInhibitor {
    BOOL inhibit = !_invalidated && _mapped && ![_cgsWindow toplevelIsOccluded] && !_fullyTransparent &&
                   _surface != NULL && _display->_idleInhibitManager != NULL &&
                   _CGSNativeConnectionDisplaySleepPrevented();
    if (inhibit && _idleInhibitor == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
        _idleInhibitor = WaylandCreateObject(_display->_idleInhibitManager,
                                             ZWP_IDLE_INHIBIT_MANAGER_CREATE_INHIBITOR,
                                             &zwp_idle_inhibitor_v1_interface, args, 0, nil);
    } else if (!inhibit && _idleInhibitor != NULL) {
        sendRequest(_idleInhibitor, ZWP_IDLE_INHIBITOR_DESTROY, WL_MARSHAL_FLAG_DESTROY);
        _idleInhibitor = NULL;
    }
}

// wp_content_type_v1 lets the compositor optimize for the kind of content a surface shows. The
// frameworks have no macOS API for this, so the backend derives it from the state it already knows:
// a fullscreen window is a game, a window visible while the process holds a display sleep assertion
// is showing video, and everything else says none.
- (void) updateContentType {
    if (_surface == NULL || _display->_contentTypeManager == NULL)
        return;
    uint32_t type = WP_CONTENT_TYPE_NONE;
    if (_fullscreenReported)
        type = WP_CONTENT_TYPE_GAME;
    else if (_mapped && ![_cgsWindow toplevelIsOccluded] && !_fullyTransparent && _CGSNativeConnectionDisplaySleepPrevented())
        type = WP_CONTENT_TYPE_VIDEO;
    if (_contentType == NULL) {
        union wl_argument args[2] = {{.o = NULL}, {.o = (struct wl_object *) _surface}};
        _contentType = WaylandCreateObject(_display->_contentTypeManager,
                                           WP_CONTENT_TYPE_MANAGER_GET_SURFACE_CONTENT_TYPE,
                                           &wp_content_type_v1_interface, args, 0, nil);
        if (_contentType == NULL)
            return;
    }
    if (type == _contentTypeValue)
        return;
    union wl_argument value[1] = {{.u = type}};
    WaylandMarshal(_contentType, WP_CONTENT_TYPE_SET_CONTENT_TYPE, NULL, 0, value);
    _contentTypeValue = type;
    if (_mapped && _configured) {
        [self commitSurface];
        [_display flush];
    }
}

// The compositor's own shortcuts (switching workspaces, for instance) must not take keys away from a
// fullscreen game; the protocol needs both the surface and the seat.
- (void) updateShortcutsInhibitor {
    BOOL inhibit = !_invalidated && _mapped && _fullscreenReported && _surface != NULL &&
                   _display->_shortcutsInhibitManager != NULL && [_display seat] != NULL;
    if (inhibit && _shortcutsInhibitor == NULL) {
        union wl_argument args[3] = {{.o = NULL}, {.o = (struct wl_object *) _surface},
                                     {.o = (struct wl_object *) [_display seat]}};
        _shortcutsInhibitor = WaylandCreateObject(_display->_shortcutsInhibitManager,
                                                  ZWP_KEYBOARD_SHORTCUTS_INHIBIT_MANAGER_INHIBIT_SHORTCUTS,
                                                  &zwp_keyboard_shortcuts_inhibitor_v1_interface,
                                                  args, 0, nil);
    } else if (!inhibit && _shortcutsInhibitor != NULL) {
        sendRequest(_shortcutsInhibitor, ZWP_KEYBOARD_SHORTCUTS_INHIBITOR_DESTROY,
                    WL_MARSHAL_FLAG_DESTROY);
        _shortcutsInhibitor = NULL;
    }
}

- (void) updateTitle {
    [_cgsWindow setProperty: kCGSWindowTitle value: (CFTypeRef) _title];
    if (_toplevel == NULL)
        return;
    [self updateToplevelTags];
}

- (void) setTitle: (NSString *) title {
    if (performOnMainThread(self, _cmd, &title))
        return;
    BOOL changed = (_title != title) && ![_title isEqualToString: title];
    [_title release];
    _title = [title copy];
    [self updateTitle];
    if (_clientDecorated && changed) {
        _decorationsDirty = YES;
        _pendingDamageFull = YES;
        [self flushBuffer];
    }
    [_display flush];
}

// A size limit of the NSWindow as a xdg_toplevel size: in window geometry coordinates, where 0
// means no limit. A value that is 0 or less, or too large to represent (the FLT_MAX of an unset
// maximum), is no limit.
static int32_t WaylandToplevelLimit(CGFloat limit, CGFloat decoration) {
    if (!(limit > 0) || limit >= (CGFloat) INT32_MAX - decoration)
        return 0;
    return (int32_t) ceil(limit + decoration);
}

- (void) updateSizeLimits {
    // A layer surface is as tall as its frame, which the window system window follows.
    if (_toplevel == NULL)
        return;

    CGFloat decorationWidth = _clientDecorated ? 2 * WaylandBorder : 0;
    CGFloat decorationHeight = _clientDecorated ? 2 * WaylandBorder + WaylandTitleHeight : 0;
    union wl_argument min[2] = {{.i = 0}, {.i = 0}};
    union wl_argument max[2] = {{.i = 0}, {.i = 0}};
    if (_styleMask & NSWindowStyleMaskFullScreen) {
        // Compositor chooses the fullscreen size; keep windowed limits out of xdg_toplevel.
    } else if (!(_styleMask & NSWindowStyleMaskResizable)) {
        min[0].i = max[0].i = (int32_t) _frame.size.width + (int32_t) decorationWidth;
        min[1].i = max[1].i = (int32_t) _frame.size.height + (int32_t) decorationHeight;
    } else if ([_delegate respondsToSelector: @selector(_minFrameSize)]) {
        NSSize minSize = [(NSWindow *) _delegate _minFrameSize];
        NSSize maxSize = [(NSWindow *) _delegate _maxFrameSize];
        min[0].i = WaylandToplevelLimit(minSize.width, decorationWidth);
        min[1].i = WaylandToplevelLimit(minSize.height, decorationHeight);
        max[0].i = WaylandToplevelLimit(maxSize.width, decorationWidth);
        max[1].i = WaylandToplevelLimit(maxSize.height, decorationHeight);
        // A maximum below the minimum is a protocol error, so the minimum wins.
        for (int i = 0; i < 2; i++)
            if (max[i].i != 0 && max[i].i < min[i].i)
                max[i].i = min[i].i;
    }
    // Double buffered: the compositor sees them with the surface's next commit.
    [_cgsWindow setToplevelMinimumSize: CGSizeMake(min[0].i, min[1].i) maximumSize: CGSizeMake(max[0].i, max[1].i)];
}

// The NSWindow's minSize, maxSize, contentMinSize or contentMaxSize changed.
- (void) sizeLimitsChanged {
    if (performOnMainThread(self, _cmd, NULL))
        return;
    if (_toplevel == NULL)
        return;
    [self updateSizeLimits];
    [_display flush];
}

- (void) setOpaque: (BOOL) value {
    if (performOnMainThread(self, _cmd, &value))
        return;
    if (_isOpaque != value && _context != nil)
        _pendingDamageFull = YES;
    _isOpaque = value;
    // Whether the window takes the mouse only where it draws can change with this. Another thread must not commit the
    // surface for it: that can fall between the main thread attaching a buffer and naming its acquire point.
    if ([NSThread isMainThread])
        [self syncDelegateProperties];
    else
        [self askMainThread: @selector(mouseCallOfOtherThread) pending: &_mouseCallPending];
}

- (void) setAlphaValue: (CGFloat) value {
    if (performOnMainThread(self, _cmd, &value))
        return;
    BOOL transparent = value <= 0;
    if (transparent != _fullyTransparent) {
        // Without alpha-modifier a fully transparent window is simply not shown (see
        // -isFullyTransparent); with it any value can be sent to the compositor.
        _fullyTransparent = transparent;
        if (transparent) {
            BOOL ordered = _shouldBeMapped;
            // Child windows shown as its popups stay ordered in: they are hidden with it and shown
            // again with it (a child window does not take its parent's alpha).
            NSArray *children = ordered ? [_display genericPopupsOfParent: self] : nil;
            [self unmap];
            _shouldBeMapped = ordered;
            [self syncHeldBack];
            for (WaylandWindow *child in children)
                if ([[[child delegate] parentWindow] _platformWindow] == self)
                    [child waitForParent];
        } else if (_shouldBeMapped) {
            // AppKit's own key window was made key earlier (see _keyboardWanted), and may have lost the keyboard since.
            if ([NSApp keyWindow] != _delegate)
                _keyboardOffered = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
            [self ensureMapped];
        }
    }
    if (_mapped) {
        [self updateAlphaModifier];
        [self updateIdleInhibitor];
    }
}

- (void) setHasShadow: (BOOL) value {
    if (performOnMainThread(self, _cmd, &value))
        return;
    if (_hasShadow != value && _context != nil)
        _pendingDamageFull = YES;
    _hasShadow = value;
}

- (CGLContextObj) cglContext {
    return NULL;
}

- (void) addEntriesToDeviceDictionary: (NSDictionary *) entries {
    [_deviceDictionary addEntriesFromDictionary: entries];
}

- (CGSubWindow *) createSubWindowWithFrame: (CGRect) frame {
    if (!_display->_eglAvailable || _invalidated) return nil;
    return [[[WaylandSubWindow alloc] initWithParentWindow: self frame: frame] autorelease];
}

#pragma mark - Geometry

- (O2Rect) frame {
    return _frame;
}

- (void) setFrame: (O2Rect) frame {
    if (performOnMainThread(self, _cmd, &frame))
        return;
    frame.size.width = MAX(frame.size.width, 1.0);
    frame.size.height = MAX(frame.size.height, 1.0);

    BOOL moved = !NSEqualPoints(frame.origin, _frame.origin);
    BOOL sized = !NSEqualSizes(frame.size, _frame.size);
    // A window the compositor maximized or tiled is shown cropped when its surface has another size than the one
    // configured (xdg-shell makes the configured size binding for maximized and fullscreen windows only, but sway
    // lays a tiled window out at its configured size whatever the surface). An application that chooses its own
    // size anyway (GoPro Player sizes its window to its video once that has loaded) is given the size the window
    // has back, as it is when a configure changes it. A window that cannot be resized keeps the size its
    // application chose, as in -applyConfigure, and the same request is not refused twice: an application that
    // sets its size on every resize would keep the window resizing for ever.
    BOOL resizable = (_styleMask & NSWindowStyleMaskResizable) != 0;
    if (sized && _configured && _popupParent == nil && !_pendingFullscreen && !_pendingResizing &&
        (_pendingMaximized || (_pendingTiled && resizable)) &&
        !(NSEqualSizes(frame.size, _refusedSize) && NSEqualSizes(_frame.size, _refusedAgainst)))
    {
        _refusedSize = frame.size;
        _refusedAgainst = _frame.size;
        frame.size = _frame.size;
        sized = NO;
        [_display performAfterRunLoopPassTarget: self action: @selector(sizeGivenBackDeferred) object: nil other: nil];
    }
    [self invalidateContextWithNewSize: frame.size];
    _frame = frame;
    // A configure sent before the compositor saw this size answers an older state (see -configured:).
    if (sized && _configured) {
        _appSizeUncommitted = YES;
    }
    // The application chose a new size: leaving fullscreen returns to it, even
    // when the compositor answers unset_fullscreen with the size it remembered.
    if (sized)
        WaylandFullscreenApplicationResized(&_fullscreenTracker,
                                            WaylandFullscreenRound(frame.size.width),
                                            WaylandFullscreenRound(frame.size.height));
    // A pop-up is placed again, a menu bar surface sized again.
    [_cgsWindow setToplevelFrame: NSRectToCGRect(_frame)];
    if (_popup != NULL && (moved || sized))
        [_display flush];
    [self updateSubwindows];
    if (sized) {
        [self updateSizeLimits];
        [self updateFullscreen];
        [_display flush];
    }
    if (!_enteredOutput)
        [self updateScale]; // the frame may be on another screen now
}

- (NSPoint) transformPoint: (CGPoint) surfacePoint {
    NSPoint offset = [self contentOffset];
    return NSMakePoint(surfacePoint.x - offset.x, _frame.size.height - surfacePoint.y + offset.y);
}

- (NSPoint) contentOffset {
    return _clientDecorated ? NSMakePoint(WaylandBorder, WaylandBorder + WaylandTitleHeight) : NSZeroPoint;
}

// Whether a point of the surface is on the client-side frame: the window system's window answers (see
// -updateClientDecorationLayout).
- (BOOL) isDecorationPoint: (CGPoint) point {
    return _clientDecorated && [_cgsWindow toplevelClientDecorationContainsPoint: point];
}

// The client-side frame AppKit draws (-drawDecorations) is hit-tested by the window system's window: the edges that
// resize, the title bar that moves, and the buttons. It is told where they are.
- (void) updateClientDecorationLayout {
    if (!_clientDecorated || (_toplevel == NULL && _subsurfaceOwner == nil)) {
        [_cgsWindow setToplevelClientDecorationLayout: NULL];
        return;
    }
    NSSize size = [self logicalSurfaceSize];
    CGRect none = CGRectNull;
    CGSToplevelDecorationLayout layout = {
        .border = WaylandBorder,
        .titleHeight = WaylandTitleHeight,
        .size = NSSizeToCGSize(size),
        .resizable = (_styleMask & NSWindowStyleMaskResizable) != 0,
        .closeButton = none,
        .miniaturizeButton = none,
        .zoomButton = none,
    };
    CGRect *buttons[] = {&layout.closeButton, &layout.miniaturizeButton, &layout.zoomButton};
    NSUInteger masks[] = {NSWindowStyleMaskClosable, NSWindowStyleMaskMiniaturizable, NSWindowStyleMaskResizable};
    for (int i = 0; i < 3; ++i)
        if (_styleMask & masks[i])
            *buttons[i] = CGRectMake(WaylandBorder + 4 + i * 20, WaylandBorder, 18, WaylandTitleHeight);
    [_cgsWindow setToplevelClientDecorationLayout: &layout];
}

// -[NSWindow performWindowDragWithEvent:]: a client cannot place a toplevel, so the compositor moves it, for the
// press that is held (xdg_toplevel.move with that press's serial). NO for a popup, or when no button is down.
- (BOOL) moveByWindowSystem {
    if (_toplevel == NULL)
        return NO;
    return [_cgsWindow beginToplevelMoveByWindowSystem] == kCGSErrorSuccess;
}

- (void) setLastKnownCursorPosition: (CGPoint) point {
    _lastMotionPos = point;
}

- (NSPoint) mouseLocationOutsideOfEventStream {
    return _lastMotionPos;
}

#pragma mark - Drawing

- (int32_t) bufferScale { return _bufferScale; }
- (CGFloat) backingScaleFactor { return _renderScale120 / 120.0; }
- (uint32_t) renderScale120 { return _renderScale120; }
// The fastest output the surface is on, 0 before it has entered one.
- (uint32_t) refreshMillihertz {
    uint32_t refresh = 0;
    for (NSValue *output in _surfaceOutputs)
        refresh = MAX(refresh, [_display refreshForOutput: [output pointerValue]]);
    return refresh;
}
- (NSSize) logicalSurfaceSize {
    return NSMakeSize(ceil(_frame.size.width) + (_clientDecorated ? 2 * WaylandBorder : 0),
        ceil(_frame.size.height) + (_clientDecorated ? 2 * WaylandBorder + WaylandTitleHeight : 0));
}

- (void) outputRemoved: (struct wl_proxy *) output {
    [_surfaceOutputs removeObject: [NSValue valueWithPointer: output]];
    [self scheduleScaleUpdate];
}

- (void) sizeGivenBackDeferred {
    // Nothing to tell the window when it already has the size it was given back.
    NSWindow *delegate = _delegate;
    if (delegate != nil && !NSEqualSizes([delegate frame].size, _frame.size)) {
        BOOL wasForced = _reportForced;
        _reportForced = _maximized || _fullscreenReported;
        @try {
            [delegate platformWindow: self frameChanged: _frame didSize: YES];
        } @finally {
            _reportForced = wasForced;
        }
        [_delegate displayIfNeeded];
    }
}

- (void) scheduleScaleUpdate {
    if (_scaleUpdatePending)
        return;
    _scaleUpdatePending = YES;
    [_display performAfterDispatchTarget: self action: @selector(scaleUpdateDeferred) object: nil other: nil];
}

// The scale of the screen the window's frame is on; a frame that is on none leaves the scale as it is.
- (void) getFrameScale: (int32_t *) scale render: (uint32_t *) render {
    NSScreen *screen = _display->_compositorVersion >= 3 ? [_delegate screen] : nil;
    if (screen == nil)
        return;
    *scale = (int32_t) [screen backingScaleFactor];
    *render = (uint32_t) *scale * 120;
}

- (void) scaleUpdateDeferred {
    _scaleUpdatePending = NO;
    [self updateScale];
}

- (void) updateScale {
    if (_delegate == nil)
        return;
    int32_t scale = _bufferScale;
    uint32_t render = _renderScale120;
    if (!_enteredOutput) {
        // The compositor tells the scale of a surface that is on an output. What the application makes before that
        // (layers and images it fills while the window is hidden) is for the screen that -[NSWindow screen] answers.
        [self getFrameScale: &scale render: &render];
    } else {
        scale = 1;
        if (_display->_compositorVersion >= 3)
            for (NSValue *output in _surfaceOutputs)
                scale = MAX(scale, [_display scaleForOutput: [output pointerValue]]);
        uint32_t preferred = [_cgsWindow toplevelPreferredScale120];
        render = preferred != 0
            ? WaylandIntegralScale120(preferred) : (uint32_t)MIN((uint64_t)scale * 120, UINT32_MAX);
    }
    if (scale == _bufferScale && render == _renderScale120) return;
    CGFloat oldScale = _renderScale120 / 120.0;
    _bufferScale = scale;
    _renderScale120 = render;
    [self updateSubwindows];
    [self dropCGContext];
    [self resetBackingTracking];
    [_cgsWindow discardPresentedBacking];
    [_delegate platformWindowDidInvalidateCGContext: self];
    // The window and its views learn of the new scale before they redraw.
    if ([_delegate respondsToSelector: @selector(platformWindow:didChangeBackingScaleFrom:)])
        [_delegate platformWindow: self didChangeBackingScaleFrom: oldScale];
    [_delegate platformWindowExposed: self
                                  inRect: NSMakeRect(0, 0, _frame.size.width,
                                                     _frame.size.height)];
    // Expose only posts a notification in Cocotron. A new backing surface
    // needs a full redraw, even when no view has invalidated its contents.
    [_delegate display];
}

// Another thread may be taking the context to draw into it (-cgContext).
- (void) dropCGContext {
    O2Context *old;

    @synchronized(self) {
        old = _context;
        _context = nil;
    }
    [old release];
}

- (O2Context *) createCGContextIfNeeded {
    if (_context == nil) {
        NSSize logical = [self logicalSurfaceSize];
        int32_t width, height;
        if (!isfinite(logical.width) || !isfinite(logical.height) || logical.width < 1 || logical.height < 1 ||
            logical.width > INT32_MAX || logical.height > INT32_MAX ||
            !WaylandScaleExtent((int32_t)logical.width, _renderScale120, INT32_MAX / 4, &width) ||
            !WaylandScaleExtent((int32_t)logical.height, _renderScale120, INT32_MAX / (width * 4), &height)) {
            NSLog(@"Wayland backend: window buffer dimensions exceed wl_shm limits");
            return nil;
        }
        O2ColorSpaceRef colorSpace = O2ColorSpaceCreateDeviceRGB();
        O2Surface *surface = [[O2Surface alloc]
                   initWithBytes: NULL
                           width: width
                          height: height
                bitsPerComponent: 8
                     bytesPerRow: 0
                      colorSpace: colorSpace
                      bitmapInfo: kO2ImageAlphaPremultipliedFirst |
                                  kO2BitmapByteOrder32Little];
        O2ColorSpaceRelease(colorSpace);
        [surface directBytes]; // made when first needed, which two threads must not do at once
        _context = [[WaylandDrawingContext alloc] initWithSurface: surface logicalSize: logical
                                                          border: _clientDecorated ? WaylandBorder : 0];
        [surface release];
        if (_context != nil) {
            _decorationsDirty = YES;
            _pendingDamageFull = YES;
            _pendingDamage = CGRectNull;
            _presentedCurrentContext = NO;
        }
    }
    return _context;
}

- (O2Context *) cgContext {
    @synchronized(self) {
        if (_context != nil)
            _pendingDamageFull = YES;
        O2Context *context = [self createCGContextIfNeeded];
        // The state of a context (its clip, its path) is for one thread, so another thread gets its own on the same pixels.
        if (context != nil && ![NSThread isMainThread])
            return [[[WaylandDrawingContext alloc] initWithSurface: [context surface]
                                                       logicalSize: [self logicalSurfaceSize]
                                                            border: _clientDecorated ? WaylandBorder : 0] autorelease];
        return [[context retain] autorelease];
    }
}

// A toplevel maps only once its surface has a buffer. A window whose content is an opaque OpenGL view is never flushed
// (-[NSWindow flushWindow] skips it), and one drawing only through its own surfaces never asks for the context, so a
// window that maps without a context, or loses it to a resize, draws and presents itself here, after the run loop pass
// that mapped or resized it. Once the application flushes the window itself, -flushBuffer ends this.
- (void) schedulePresentWithoutFlush {
    [_display performAfterRunLoopPassTarget: self action: @selector(presentBackingWithoutFlush) object: nil other: nil];
}

- (void) presentBackingWithoutFlush {
    // -[NSWindow display] draws nothing for a window that is not visible (an unmap can be pending while _mapped is set).
    if (!_mapped || !_backingNeedsOwnPresent || _presentingOwnBacking || _flushDisabledDepth > 0 ||
        ![_delegate isVisible])
        return;
    if (_context != nil && _presentedCurrentContext)
        return;
    if (_context == nil && [self cgContext] == nil)
        return;
    _presentingOwnBacking = YES;
    @try {
        [_delegate display];
        [self flushBackingBuffer];
    } @finally {
        _presentingOwnBacking = NO;
    }
}

- (void) disableFlushWindow {
    _flushDisabledDepth++;
}

// What -presentBackingWithoutFlush found the flush disabled for is done when the application allows flushing again.
- (void) enableFlushWindow {
    if (_flushDisabledDepth > 0)
        _flushDisabledDepth--;
    if (_flushDisabledDepth == 0 && _backingNeedsOwnPresent && !_presentingOwnBacking &&
        (_context == nil || !_presentedCurrentContext))
        [self schedulePresentWithoutFlush];
}

- (void) invalidateContextWithNewSize: (NSSize) size {
    if (!NSEqualSizes(_frame.size, size)) {
        _frame.size = size;
        [self updateClientDecorationLayout];
        [self dropCGContext];
        [self resetBackingTracking];
        [_cgsWindow discardPresentedBacking];
        [_delegate platformWindowDidInvalidateCGContext: self];
        if (_mapped && _backingNeedsOwnPresent)
            [self schedulePresentWithoutFlush];
    }
}

- (void) dirtyRect: (CGRect) rect {
    if (_context == nil || _pendingDamageFull || CGRectIsNull(rect))
        return;
    if (!isfinite(rect.origin.x) || !isfinite(rect.origin.y) ||
        !isfinite(rect.size.width) || !isfinite(rect.size.height)) {
        _pendingDamageFull = YES;
        return;
    }
    if (rect.size.width <= 0 || rect.size.height <= 0)
        return;
    size_t width = 0, height = 0;
    @synchronized(self) {
        O2Surface *surface = [_context surface];
        if (surface != nil) {
            width = O2SurfaceGetWidth(surface);
            height = O2SurfaceGetHeight(surface);
        }
    }
    NSSize logical = [self logicalSurfaceSize];
    if (width == 0 || height == 0 || logical.width <= 0 || logical.height <= 0) {
        _pendingDamageFull = YES;
        return;
    }
    CGFloat border = _clientDecorated ? WaylandBorder : 0;
    CGFloat sx = (CGFloat) width / logical.width;
    CGFloat sy = (CGFloat) height / logical.height;
    CGFloat px0 = floor((rect.origin.x + border) * sx) - 1.0;
    CGFloat px1 = ceil((rect.origin.x + rect.size.width + border) * sx) + 1.0;
    CGFloat py0 = floor((CGFloat) height - (rect.origin.y + rect.size.height + border) * sy) - 1.0;
    CGFloat py1 = ceil((CGFloat) height - (rect.origin.y + border) * sy) + 1.0;
    CGRect full = CGRectMake(0, 0, (CGFloat) width, (CGFloat) height);
    CGRect backingRect = CGRectIntersection(CGRectMake(px0, py0, px1 - px0, py1 - py0), full);
    if (CGRectIsNull(backingRect) || backingRect.size.width <= 0 || backingRect.size.height <= 0)
        return;
    _pendingDamage = CGRectIsNull(_pendingDamage) ? backingRect : CGRectUnion(_pendingDamage, backingRect);
}

- (void) drawDecorations {
    if (!_clientDecorated || _context == nil || !_decorationsDirty)
        return;
    _pendingDamageFull = YES;
    [NSGraphicsContext saveGraphicsState];
    O2ContextSaveGState(_context);
    @try {
        [NSGraphicsContext setCurrentContext:
            [NSGraphicsContext graphicsContextWithGraphicsPort: (CGContextRef) _context flipped: NO]];
        O2ContextResetClip(_context);
        O2ContextSetCTM(_context, O2AffineTransformIdentity);
        CGFloat w = _frame.size.width, h = _frame.size.height;
        CGFloat gray = _darkFrame ? (_activated ? 0.24 : 0.18) : (_activated ? 0.82 : 0.92);
        [[NSColor colorWithCalibratedWhite: gray alpha: 1] set];
        NSRectFill(NSMakeRect(-WaylandBorder, h, w + 2 * WaylandBorder,
                              WaylandTitleHeight + WaylandBorder));
        NSRectFill(NSMakeRect(-WaylandBorder, -WaylandBorder, w + 2 * WaylandBorder, WaylandBorder));
        NSRectFill(NSMakeRect(-WaylandBorder, 0, WaylandBorder, h));
        NSRectFill(NSMakeRect(w, 0, WaylandBorder, h));
        NSUInteger masks[] = {NSWindowStyleMaskClosable, NSWindowStyleMaskMiniaturizable,
                               NSWindowStyleMaskResizable};
        NSColor *colors[] = {[NSColor redColor], [NSColor yellowColor], [NSColor greenColor]};
        // As +[NSWindow standardWindowButton:forStyleMask:]: none of these bits, no buttons. Our sheets have none.
        BOOL hasButtons = (_styleMask & (masks[0] | masks[1] | masks[2])) != 0;
        for (int i = 0; hasButtons && i < 3; ++i) {
            [(_styleMask & masks[i] ? colors[i] : [NSColor grayColor]) set];
            [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(7 + i * 20, h + 8, 12, 12)] fill];
        }
        CGFloat titleX = hasButtons ? 76 : 7;
        [_title drawInRect: NSMakeRect(titleX, h + 6, MAX(0, w - titleX - 14), 18)
           withAttributes: [NSDictionary dictionaryWithObjectsAndKeys: [NSFont systemFontOfSize: 12],
                                                                       NSFontAttributeName,
                                                                       _darkFrame ? [NSColor whiteColor] : [NSColor blackColor],
                                                                       NSForegroundColorAttributeName, nil]];
        _decorationsDirty = NO;
    } @finally {
        O2ContextRestoreGState(_context);
        [NSGraphicsContext restoreGraphicsState];
    }
}

// The edge line of a borderless window with a shadow (see -[NSWindow _drawShadowEdgeIntoContext:size:scale:]): the
// compositor draws no frame for it, and none is guaranteed to draw a shadow.
- (void) drawShadowEdge {
    if (![_delegate hasShadow] || _clientDecorated || [self hasTitlebar] || _context == nil)
        return;
    [_delegate _drawShadowEdgeIntoContext: _context size: NSSizeToCGSize(_frame.size) scale: [self backingScaleFactor]];
}

- (void) flushBuffer {
    _backingNeedsOwnPresent = NO;
    [self flushBackingBuffer];
}

- (void) flushBackingBuffer {
    if (_context == nil)
        return;
    [self drawDecorations];
    if (_presentedCurrentContext && !_pendingDamageFull && CGRectIsNull(_pendingDamage))
        return;
    [self drawShadowEdge];
    O2ContextFlush(_context);
    [self presentBacking];
}

// Gives the window system window the backing and the scale it was drawn at. The window system window keeps them and shows
// the backing, at most once per frame callback, when the window is ready for a frame (it is mapped, its configure is applied
// and no change of fullscreen waits for the compositor); the backing is copied once, into the buffer of that frame.
- (void) presentBacking {
    if (_context == nil)
        return;
    O2Surface *surface = [_context surface];
    size_t width = O2SurfaceGetWidth(surface);
    size_t height = O2SurfaceGetHeight(surface);
    const uint8_t *pixels = O2SurfaceGetPixelBytes(surface);
    size_t stride = O2SurfaceGetBytesPerRow(surface);
    if (pixels == NULL || width == 0 || height == 0 || stride < width * 4)
        return;
    CGRect damage = (_pendingDamageFull || !_presentedCurrentContext || CGRectIsNull(_pendingDamage))
        ? CGRectMake(0, 0, width, height) : _pendingDamage;
    [_cgsWindow setPresentedBackingScale: _renderScale120
                            integerScale: _bufferScale
                             logicalSize: NSSizeToCGSize([self logicalSurfaceSize])];
    if ([_cgsWindow presentBackingBytes: pixels
                                  width: width
                                 height: height
                            bytesPerRow: stride
                                 damage: damage
                                 opaque: _isOpaque
                                  owner: _context]) {
        _pendingDamage = CGRectNull;
        _pendingDamageFull = NO;
        _presentedCurrentContext = YES;
    }
}

#pragma mark - Events

- (void) handleEvent: (uint32_t) opcode
                kind: (WaylandObjectKind) kind
               proxy: (struct wl_proxy *) proxy
           arguments: (union wl_argument *) args
{
    switch (kind) {
    case WaylandObjectSurface:
        if (opcode == WP_SURFACE_EV_ENTER) {
            [_surfaceOutputs addObject: [NSValue valueWithPointer: args[0].o]];
            _enteredOutput = YES;
            [self scheduleScaleUpdate];
        } else if (opcode == WP_SURFACE_EV_LEAVE) {
            [self outputRemoved: (struct wl_proxy *) args[0].o];
        }
        break;
    case WaylandObjectToplevelSession:
        // The event only says the compositor used the state saved under this name; the state itself
        // arrives with the following configure, which is handled as an ordinary toplevel configure.
        break;

    default:
        break;
    }
}

#pragma mark - Window system events

static void WaylandWindowToplevelEvent(CGSWindow *window, const CGSToplevelEvent *event, void *info) {
    [(WaylandWindow *) info toplevelEvent: event];
}

// What the window system window says of the window.
- (void) toplevelEvent: (const CGSToplevelEvent *) event {
    switch (event->kind) {
    case kCGSToplevelEventWillShow:
        [self roleCreated];
        break;
    case kCGSToplevelEventCloseRequested:
        [self closeRequested];
        break;
    case kCGSToplevelEventConfigured:
        [self configured: &event->configure];
        break;
    case kCGSToplevelEventDismissed:
        [self dismissed];
        break;
    case kCGSToplevelEventModalCovered:
        if (_mapped && !_invalidated && _delegate == [NSApp modalWindow]) {
            [self mapAgain];
            [_display flush];
        }
        break;
    case kCGSToplevelEventInputMethodPreedit:
    case kCGSToplevelEventInputMethodCommit:
    case kCGSToplevelEventInputMethodDeleteSurrounding:
        [_inputMethod handleToplevelEvent: event];
        break;
    case kCGSToplevelEventOcclusionChanged:
        // Whether the compositor still repaints the window: what depends on it follows.
        [_display performAfterDispatchTarget: self action: @selector(occlusionChangedDeferred) object: nil other: nil];
        break;
    case kCGSToplevelEventMiniaturized:
        if (!_invalidated)
            [_delegate platformWindowMiniaturized: self];
        break;
    case kCGSToplevelEventDeminiaturized:
        // A window being invalidated (-dealloc does it) has no NSWindow to tell.
        if (!_invalidated)
            [_delegate platformWindowDeminiaturized: self];
        break;
    case kCGSToplevelEventParentLost:
        // The compositor dropped the relation with the parent: a dialog needs one.
        [self updateDialogForToplevel];
        // A window attached to the owner that went away is shown again, attached to another window or on its own.
        // The role can go while the program moves the window, outside any dispatch of compositor events: schedule the run.
        if (_subsurfaceOwner != nil)
            [_display performAfterRunLoopPassTarget: self action: @selector(ownerLostDeferred:) object: [NSNumber numberWithUnsignedInteger: _surfaceGeneration] other: nil];
        break;
    case kCGSToplevelEventDisplayLeft:
        [_display performAfterRunLoopPassTarget: self action: @selector(displayLeftDeferred:) object: [NSNumber numberWithUnsignedInteger: _surfaceGeneration] other: nil];
        break;
    case kCGSToplevelEventContentsShown:
        [_display performAfterRunLoopPassTarget: _display
                                         action: @selector(mapPopupsWaitingForParent)
                                         object: nil
                                          other: nil];
        break;
    case kCGSToplevelEventPreferredScaleChanged:
        [self scheduleScaleUpdate];
        break;
    default:
        break;
    }
}

// The window system window made the role, and is about to commit the surface for the first time: what goes to the
// compositor before that is told now.
- (void) roleCreated {
    CGSWindowWayland *window = (CGSWindowWayland *) _cgsWindow;
    _xdgSurface = [window xdgSurfaceProxy];
    _toplevel = [window toplevelProxy];
    _popup = [window popupProxy];
    _layerSurface = [window layerSurfaceProxy];

    if (_toplevel != NULL) {
        [self updateTitle];
        [self updateFullscreen];
        [self updateSizeLimits];
        [self updateLevelParent];
        [self updateDialogForToplevel];
        [self updateDecorationMode];
        [self updateApplicationMenu];
        [self updateTaskbarPresence];
        _toplevelIconSet = NO;
        [self updateToplevelIcon];
        // The session request has to precede the initial commit on the surface.
        [self joinSessionBeforeCommit];
    }
    [self updateIgnoresMouse];
    // The multiplier is double-buffered, so it has to be set before the surface's first commit.
    [self updateAlphaModifier];
}

// The end of a configure sequence of the compositor: apply the toplevel state.
- (void) configured: (const CGSToplevelConfigure *) configure {
    if (_layerSurface != NULL) {
        // A zero size leaves the choice to the client. A window at its frame has the size it asked for.
        BOOL placed = ![self isMenuBar];
        _pendingWidth = placed ? 0 : configure->width != 0 ? configure->width : (int32_t) ceil(_frame.size.width);
        _pendingHeight = placed ? 0 : configure->height != 0 ? configure->height : (int32_t) ceil(_frame.size.height);
        if (!placed)
            _pendingActivated = NO;
        _pendingMaximized = _pendingFullscreen = _pendingTiled = NO;
        [self scheduleConfigureApply];
        return;
    }
    _pendingWidth = configure->width;
    _pendingHeight = configure->height;
    _pendingActivated = configure->activated;
    _pendingMaximized = configure->maximized;
    _pendingFullscreen = configure->fullscreen;
    _pendingTiled = configure->tiled;
    // The size the application asked for with -setFrame: is its own until the compositor has seen it: a configure that was sent
    // before that (the compositor learns of a size from the commit, and the events of a connection come in the order they were
    // sent) answers an older state: a window that was made smaller and is configured again when its size limits are sent with
    // the next commit, as a compositor that has a minimum size does, for instance. It may be received after the commit: if it
    // were obeyed then, the window would commit the older size, the compositor would answer the size committed before with a
    // configure of its own, and the two sizes would take turns for ever. A configure sent after the compositor saw the commit
    // may answer it (a compositor that clamps the size it saw), and is obeyed. A window that is occluded gets no frame
    // callbacks and may not commit what the application asked for, and the compositor may ask for any size meanwhile: it takes
    // configures as it always did.
    if (_appSizeUncommitted) {
        CGSize committed = [_cgsWindow presentedBackingLogicalSize];
        NSSize logical = [self logicalSurfaceSize];
        if ((committed.width == (int32_t) logical.width && committed.height == (int32_t) logical.height &&
             [_cgsWindow presentedBackingSizeReachedWindowSystem]) ||
            [_cgsWindow toplevelIsOccluded])
            _appSizeUncommitted = NO;
    }
    _pendingOlderThanAppSize = _appSizeUncommitted;
    _pendingResizing = configure->resizing;
    // Configures that are applied together answer the changes of all of them.
    _pendingAnswersDecoration = _pendingAnswersDecoration || configure->answersDecorationRequest;
    if (_popup != NULL || _subsurfaceOwner != nil) {
        _pendingPopupX = configure->popupX;
        _pendingPopupY = configure->popupY;
    }
    if (_subsurfaceOwner != nil && configure->placementChanged)
        _pendingSubsurfaceMoved = YES;
    if (configure->decorationReported)
        _pendingClientDecorated = configure->clientDecorated;
    [self scheduleConfigureApply];
}

// The compositor took the window away: a pop-up it dismissed, or the menu bar whose output is gone.
- (void) dismissed {
    NSUInteger generation = _surfaceGeneration;
    if (_layerSurface != NULL) {
        // It is not a window the user closed, so it is only hidden.
        [_display performAfterDispatchTarget: self
                                      action: @selector(layerDismissedDeferred:)
                                      object: [NSNumber numberWithUnsignedInteger: generation]
                                       other: nil];
    } else if (_popup != NULL) {
        BOOL tooltip = [self isTooltip];
        [_display performAfterDispatchTarget: self
                                      action: @selector(popupDismissedDeferred:tooltip:)
                                      object: [NSNumber numberWithUnsignedInteger: generation]
                                       other: [NSNumber numberWithBool: tooltip]];
    }
}

- (void) ownerLostDeferred: (NSNumber *) generation {
    if (_invalidated || _surfaceGeneration != [generation unsignedIntegerValue] || _subsurfaceOwner == nil)
        return;
    BOOL wanted = _shouldBeMapped;
    if (wanted)
        [self mapAgain];
    else
        [self unmapUnsynced];
    [_display flush];
}

- (void) layerDismissedDeferred: (NSNumber *) generation {
    if (!_mapped || _surfaceGeneration != [generation unsignedIntegerValue])
        return;
    BOOL orderedOut = _unmapPending;
    [self unmap];
    if ([self isMenuBar]) {
        [_delegate orderOut: nil];
        return;
    }
    if (orderedOut)
        return;
    // The window stays ordered in, and is shown on the displays that are left: now, when they are known, or once they are
    // (-outputsChanged).
    _shouldBeMapped = _mapDeferred = YES;
    if ([(CGSWindowWayland *) _cgsWindow placedLayerSurfaceLeftOutput])
        [self ensureMapped];
    [self syncHeldBack];
}

- (void) displayLeftDeferred: (NSNumber *) generation {
    // A window the user is dragging keeps its surface, which the pointer's events go to until the button is released (see
    // -pointerReleased).
    if (_mapped && !_unmapPending && _surfaceGeneration == [generation unsignedIntegerValue] &&
        ![_display pointerHeldInWindow: self] &&
        [(CGSWindowWayland *) _cgsWindow placedLayerSurfaceLeftOutput])
        [self mapAgain];
}

- (void) pointerReleased {
    if (_layerSurface != NULL && ![self isMenuBar])
        [_display performAfterRunLoopPassTarget: self action: @selector(displayLeftDeferred:) object: [NSNumber numberWithUnsignedInteger: _surfaceGeneration] other: nil];
}

- (void) popupDismissedDeferred: (NSNumber *) generation tooltip: (NSNumber *) tooltip {
    if (!_mapped || _surfaceGeneration != [generation unsignedIntegerValue])
        return;
    // Dismissing a tool tip must not cancel menu tracking.
    if (_genericPopup && [[_delegate parentWindow] _platformWindow] == _popupParent) {
        // Only the application orders a child window out, but Sway dismisses the popups of a window that loses the focus.
        // It comes back after the next change of the focus, not before: a compositor may dismiss it each time.
        NSArray *children = [_display genericPopupsOfParent: self];
        [self unmap];
        [self waitForParent];
        _popupDismissed = YES;
        for (WaylandWindow *child in children)
            if ([[[child delegate] parentWindow] _platformWindow] == self)
                [child waitForParent];
    } else if ([tooltip boolValue] || _genericPopup) {
        [self unmap];
    } else {
        [_display cancelPopupMenus];
        [_display menuGrabEndedByCompositor];
    }
}

- (void) occlusionChangedDeferred {
    if (_invalidated)
        return;
    [self updateIdleInhibitor];
    if ([_delegate respondsToSelector: @selector(platformWindowOcclusionChanged:)])
        [_delegate platformWindowOcclusionChanged: self];
}

// The window system window follows the frame of this one (a pop-up is placed relative to its parent's, a menu bar sized
// like its frame); this tells it of a frame the compositor changed.
- (void) syncCGFrame {
    [(CGSWindowWayland *) _cgsWindow noteToplevelFrame: NSRectToCGRect(_frame)];
}

- (void) scheduleConfigureApply {
    if (_configureUpdatePending)
        return;
    _configureUpdatePending = YES;
    NSNumber *generation = [NSNumber numberWithUnsignedInteger: _surfaceGeneration];
    // The configure of a window attached to its owner is the window system's own (nothing the compositor sent, so no
    // dispatch of compositor events follows it): it asks for a pass of the run loop.
    if (_subsurfaceOwner != nil)
        [_display performAfterRunLoopPassTarget: self action: @selector(configureUpdateDeferred:) object: generation other: nil];
    else
        [_display performAfterDispatchTarget: self action: @selector(configureUpdateDeferred:) object: generation other: nil];
}

- (void) configureUpdateDeferred: (NSNumber *) generation {
    if (!_mapped || _surfaceGeneration != [generation unsignedIntegerValue])
        return;
    _configureUpdatePending = NO;
    [self applyConfigure];
}

- (void) applyConfigure {
    // A fullscreen window has no frame of its own to draw.
    BOOL clientDecorated = [self wantsClientDecoration];
    BOOL decorationChanged = clientDecorated != _clientDecorated;
    _clientDecorated = clientDecorated;
    if (decorationChanged && _configured && !_pendingMaximized && !_pendingFullscreen &&
        !_fullscreenTracker.active && !_pendingTiled && !_pendingResizing && _popupParent == nil) {
        // The frame keeps its size: the surface gets or loses the client-side frame around it.
        _pendingWidth = (int32_t) ceil(_frame.size.width) + (clientDecorated ? 2 * WaylandBorder : 0);
        _pendingHeight = (int32_t) ceil(_frame.size.height) + (clientDecorated ? 2 * WaylandBorder + WaylandTitleHeight : 0);
    }
    // The size a window had before it was forced to another one comes back when it is neither maximized nor
    // fullscreen any more (also through fullscreen, which the tracker would restore to the forced size).
    if (!_maximized && _pendingMaximized && !_fullscreenReported && !_pendingFullscreen && _unmaximizedSize.width == 0)
        _unmaximizedSize = _frame.size;
    BOOL restoring = _unmaximizedSize.width > 0 && !_pendingMaximized && !_pendingFullscreen;
    _maximized = _pendingMaximized;
    // A window that is neither tiled nor maximized any more may be refused a size again later (see -setFrame:).
    if (!_pendingTiled && !_pendingMaximized)
        _refusedSize = _refusedAgainst = NSZeroSize;
    if (decorationChanged) {
        [self dropCGContext];
        [self resetBackingTracking];
        [_cgsWindow discardPresentedBacking];
        [_delegate platformWindowDidInvalidateCGContext: self];
        if (_mapped && _backingNeedsOwnPresent)
            [self schedulePresentWithoutFlush];
        [self updateSizeLimits];
    }
    int32_t width, height;
    BOOL leavingFullscreen = _fullscreenTracker.active && !_pendingFullscreen;
    WaylandFullscreenConfigure(&_fullscreenTracker, _pendingFullscreen,
            WaylandFullscreenRound(_frame.size.width), WaylandFullscreenRound(_frame.size.height),
            _pendingWidth - (_clientDecorated ? 2 * WaylandBorder : 0),
            _pendingHeight - (_clientDecorated ? 2 * WaylandBorder + WaylandTitleHeight : 0),
            &width, &height);
    // A window that is fullscreen from the start was never shown with a size of its own, so the size a compositor
    // sends when it leaves fullscreen is not one it remembered: sway takes the title bar and borders it draws out of
    // the window's size once more (a 400x300 window comes back as 396x276). The window's size from before wins, as
    // one the application chose does.
    if (_pendingFullscreen && _fullscreenBeforeShown) {
        _fullscreenBeforeShown = NO;
        WaylandFullscreenApplicationResized(&_fullscreenTracker,
                                            _fullscreenTracker.savedWidth, _fullscreenTracker.savedHeight);
    }
    // A window that cannot be resized keeps the size it asked for (its minimum and maximum size are both that
    // size). A compositor may still configure another one, for instance after the work area changed when a
    // layer-shell bar appeared; xdg-shell lets the client choose the surface size, and following the compositor
    // here would draw a window of the new size around content that stays the old size, leaving an unpainted strip.
    if (_popupParent == nil && !_pendingFullscreen && (!leavingFullscreen || restoring) && !_pendingMaximized &&
        !(_styleMask & NSWindowStyleMaskResizable) && _frame.size.width > 0 && _frame.size.height > 0)
    {
        // Back from maximized it goes to the size it had, not to the size forced on it.
        NSSize keep = restoring ? _unmaximizedSize : _frame.size;
        width = WaylandFullscreenRound(keep.width);
        height = WaylandFullscreenRound(keep.height);
    }
    // The configure that ends a resize carries the compositor's size, which is not the adjusted one if its last
    // changes did not change what the window made of them (seen with sway): that one is adjusted too.
    BOOL resizeEnds = !_pendingResizing && _resizeStartSize.width > 0;
    if (_pendingResizing && _resizeStartSize.width == 0)
        _resizeStartSize = _frame.size;
    // The size the user drags a floating window to is a proposal: xdg-shell lets the client commit another one,
    // so the window's aspect ratio and its delegate get to adjust it (see -platformWindow:frameSizeWillChange:).
    if ((_pendingResizing || resizeEnds) && _configured && _popupParent == nil && !_pendingFullscreen && !_pendingMaximized &&
        !_pendingTiled && (_styleMask & NSWindowStyleMaskResizable) && width > 0 && height > 0)
    {
        NSSize adjusted = [_delegate platformWindow: self frameSizeWillChange: NSMakeSize(width, height)];
        if (adjusted.width >= 1 && adjusted.height >= 1) {
            width = (int32_t) floor(adjusted.width + 0.5);
            height = (int32_t) floor(adjusted.height + 0.5);
        }
    }
    if (!_pendingResizing)
        _resizeStartSize = NSZeroSize;
    BOOL firstConfigure = !_configured;
    _configured = YES;
    if (firstConfigure) {
        [_display performAfterDispatchTarget: _display
                                      action: @selector(mapPopupsWaitingForParent)
                                      object: nil
                                       other: nil];
    }

    // Tell the delegate when the compositor's fullscreen state changes.
    BOOL fullscreenChanged = _pendingFullscreen != _fullscreenReported;
    _fullscreenReported = _pendingFullscreen;
    [self updateShortcutsInhibitor];
    [self updateContentType];

    BOOL sized = NO;
    BOOL moved = NO;
    if (_popupParent != nil) {
        NSRect parent = [_popupParent frame];
        NSPoint offset = [_popupParent contentOffset];
        NSPoint origin = NSMakePoint(parent.origin.x + _pendingPopupX - offset.x,
                NSMaxY(parent) - _pendingPopupY + offset.y - _pendingHeight);
        moved = !NSEqualPoints(_frame.origin, origin);
        _frame.origin = origin;
        [self syncCGFrame];
    } else if (_subsurfaceOwner != nil && _pendingSubsurfaceMoved) {
        // The user moved the window by its title bar: the place in the owner's surface is the window system's answer.
        _pendingSubsurfaceMoved = NO;
        NSRect parent = [_subsurfaceOwner frame];
        NSPoint parentOffset = [_subsurfaceOwner contentOffset];
        NSPoint offset = [self contentOffset];
        NSPoint origin = NSMakePoint(parent.origin.x - parentOffset.x + _pendingPopupX + offset.x,
                NSMaxY(parent) + parentOffset.y - _pendingPopupY - offset.y - _frame.size.height);
        moved = !NSEqualPoints(_frame.origin, origin);
        _frame.origin = origin;
        [self syncCGFrame];
    }
    // On a floating window a configure is not a request for a size when it carries the size the compositor already
    // knows (the surface it saw committed last: it answers a mode, a state or an activation change), and neither is
    // a size the compositor chose while it handled our request for the decoration mode (the configures that come
    // before its answer to the sync that follows the request): a compositor that draws the title bar takes it out
    // of the old frame. The client keeps the size it chose since, and the compositor sees it at the next commit. A compositor that
    // resizes the window to another size is obeyed, also back to a size of the past. Where the size is binding
    // (xdg-shell says so for maximized and fullscreen windows; the compositors we know lay a tiled window or one that
    // is being resized out at the configured size) the size is always taken. Neither is a configure that was
    // sent before the compositor saw the size the application set with -setFrame: (see -configured:). The size a
    // window goes back to when it leaves fullscreen is taken too: it may be the size of the last commit, when the
    // window left fullscreen before it committed at the fullscreen size.
    BOOL binding = _popupParent != nil || _pendingFullscreen || leavingFullscreen || _pendingMaximized || _pendingTiled ||
            _pendingResizing;
    CGSize committed = [_cgsWindow presentedBackingLogicalSize];
    BOOL known = committed.width > 0 && _pendingWidth == (int32_t) committed.width && _pendingHeight == (int32_t) committed.height;
    BOOL appSizeNewer = !binding && _pendingOlderThanAppSize;
    BOOL notARequest = !binding && !restoring && (_pendingAnswersDecoration || known || appSizeNewer);
    _pendingAnswersDecoration = _pendingOlderThanAppSize = NO;
    if (width > 0 && height > 0 && !notARequest &&
        (width != WaylandFullscreenRound(_frame.size.width) ||
         height != WaylandFullscreenRound(_frame.size.height)))
    {
        // Keep the top edge where it was, as the compositor does on screen.
        O2Rect frame = _frame;
        if (_popupParent == nil)
            frame.origin.y += frame.size.height - height;
        frame.size = NSMakeSize(width, height);
        // Nothing is shown from the new backing before the window has drawn it (see -configureReportDeferred:).
        [_cgsWindow toplevelConfigureApplying];
        [self invalidateContextWithNewSize: frame.size];
        _frame = frame;
        _appSizeUncommitted = NO;
        [self syncCGFrame];
        sized = YES;
        if ((!(_styleMask & NSWindowStyleMaskResizable) && !_pendingMaximized) || decorationChanged)
            [self updateSizeLimits];
    }

    // A fullscreen window is the screen's frame; the compositor places it, a client has no position of its own.
    NSRect screenFrame;
    if (_pendingFullscreen && _popupParent == nil &&
        [_display fullscreenScreenFrameForSize: _frame.size entered: _surfaceOutputs frame: &screenFrame] &&
        !NSEqualPoints(_frame.origin, screenFrame.origin))
    {
        _frame.origin = screenFrame.origin;
        [self syncCGFrame];
        moved = YES;
    }

    [self updateSubwindows];
    [self recheckFullscreen];

    if (fullscreenChanged) {
        [_display performAfterDispatchTarget: self
                                      action: @selector(fullScreenChangedDeferred:)
                                      object: [NSNumber numberWithBool: _fullscreenReported]
                                       other: nil];
    }

    [(CGSWindowWayland *) _cgsWindow setToplevelContentOffset: NSPointToCGPoint([self contentOffset])];
    [self updateClientDecorationLayout];

    BOOL activationChanged = _pendingActivated != _activated;
    BOOL activated = _pendingActivated;
    if (activationChanged) {
        [_display performAfterDispatchTarget: _display action: @selector(mapDismissedPopups) object: nil other: nil];
    }
    // The compositor answered a request for the focus without activating the window (it may refuse, or give the
    // focus elsewhere): the window no longer awaits the activation. The first configure only maps the window.
    if (!firstConfigure && !activated) {
        _keyRequested = NO;
        _pendingActivationReports = 0;
    }
    _activated = activated;
    if (activationChanged && _clientDecorated) {
        _decorationsDirty = YES;
        _pendingDamageFull = YES;
    }

    if (firstConfigure || sized || moved || activationChanged || decorationChanged) {
        BOOL reportsActivation = activationChanged && activated;
        if (reportsActivation)
            _pendingActivationReports++;
        if (firstConfigure || sized)
            _sizeSerial++;
        // Not every caller is followed by a dispatch, and presenting may wait for this report: ask for a pass.
        [_display performAfterRunLoopPassTarget: self
                                         action: @selector(configureReportDeferred:sizeSerial:)
                                         object: [NSNumber numberWithUnsignedInteger: (firstConfigure ? 1 : 0) | (sized ? 2 : 0) |
                                                         (moved ? 4 : 0) | (activationChanged ? 8 : 0) |
                                                         (decorationChanged ? 16 : 0) | (reportsActivation ? 32 : 0) |
                                                         (_pendingMaximized || _pendingFullscreen ? 128 : 0) |
                                                         (activated ? 64 : 0)]
                                          other: [NSNumber numberWithUnsignedInteger: _sizeSerial]];
    }

    if (restoring)
        _unmaximizedSize = NSZeroSize;
    [self showBackingIfSizeReported];
}

// The window system window may show the backing again. Not while the NSWindow still has to hear of a new size:
// what it draws until then has the old layout.
- (void) showBackingIfSizeReported {
    if (_sizeSerial == _reportedSizeSerial)
        [_cgsWindow toplevelConfigureApplied];
}

// The NSWindow has laid out and displayed the size of the report `flags`. A report left over from an earlier
// mapping must not let the new surface present before its first configure.
- (void) sizeReported: (NSUInteger) flags serial: (NSUInteger) serial {
    if ((flags & 3) == 0)
        return;
    _reportedSizeSerial = MAX(_reportedSizeSerial, serial);
    if (_configured)
        [self showBackingIfSizeReported];
}

// What -applyConfigure tells the window and the delegate once the events are dispatched. `flags` holds the
// conditions that were known there: first configure 1, sized 2, moved 4, activation changed 8, decoration changed 16,
// reports activation 32, activated 64, forced size (maximized or fullscreen) 128.
- (void) configureReportDeferred: (NSNumber *) flags sizeSerial: (NSNumber *) sizeSerial {
    NSUInteger mask = [flags unsignedIntegerValue];
    BOOL firstConfigure = (mask & 1) != 0, sized = (mask & 2) != 0, moved = (mask & 4) != 0;
    BOOL activationChanged = (mask & 8) != 0, decorationChanged = (mask & 16) != 0;
    BOOL reportsActivation = (mask & 32) != 0, activated = (mask & 64) != 0;
    if (reportsActivation && _pendingActivationReports > 0)
        _pendingActivationReports--;
    NSWindow *delegate = _delegate;
    NSUInteger serial = [sizeSerial unsignedIntegerValue];
    if (delegate == nil) {
        [self sizeReported: mask serial: serial];
        return;
    }
    // Release the hold even if a callback raises: nothing else would until the next new size.
    @try {
        if (sized || moved) {
            _reportForced = (mask & 128) != 0;
            [delegate platformWindow: self
                        frameChanged: _frame
                             didSize: sized];
            _reportForced = NO;
        }
        if (firstConfigure || sized)
            [delegate platformWindowExposed: self
                                     inRect: NSMakeRect(0, 0,
                                                        _frame.size.width,
                                                        _frame.size.height)];
        if (firstConfigure || sized || decorationChanged)
            [delegate display];
        else if (activationChanged)
            [self flushBuffer];
    } @finally {
        [self sizeReported: mask serial: serial];
    }
    // The window was ordered out since: the focus it had went away with it, and must not make it key now.
    if (activationChanged && activated && !_shouldBeMapped)
        return;
    // The compositor activates no popup. One that was made the key window before it was shown becomes it now.
    if (firstConfigure && _genericPopup && _keyRequested && [delegate canBecomeKeyWindow] && ![delegate isKeyWindow])
        [self makeKey];
    if (activationChanged && activated) {
        [_display windowActivated: self];
        if ([delegate attachedSheet] != nil)
            [[delegate attachedSheet] makeKeyAndOrderFront: delegate];
        else
            [self reportActivationDisplayingIfNeeded: YES];
    } else if (activationChanged && ![_display applicationKeepsFocusOfWindow: self]) {
        [delegate platformWindowDeactivated: self
                    checkForAppDeactivation: NO];
        [_display applicationFocusMayHaveLeft];
    }
}

// Whether the frame being reported is a size the compositor forces (xdg-shell: maximized and fullscreen sizes are
// binding), as the configure it comes from had it; only true while -configureReportDeferred:sizeSerial: or -sizeGivenBackDeferred reports it.
- (NSSize) resizeStartFrameSize {
    return _resizeStartSize.width > 0 ? _resizeStartSize : _frame.size;
}

- (BOOL) frameSizeIsForced {
    return _reportForced;
}

// Whether the compositor currently holds the window fullscreen.
- (BOOL) isFullScreen {
    return _mapped && [_cgsWindow toplevelIsFullscreen];
}

// Whether the compositor dictates the window's size (fullscreen, maximized, or a resizable tiled
// window), so automatic constraint-based window fitting must not override it.
- (BOOL) hasCompositorBoundSize {
    BOOL resizable = (_styleMask & NSWindowStyleMaskResizable) != 0;
    return _toplevel != NULL && _configured && _popupParent == nil &&
           (_pendingFullscreen || _pendingMaximized || (_pendingTiled && resizable));
}

- (void) fullScreenChangedDeferred: (NSNumber *) fullscreen {
    if ([_delegate respondsToSelector: @selector(platformWindow:didChangeFullScreen:)])
        [_delegate platformWindow: self didChangeFullScreen: [fullscreen boolValue]];
}

- (void) closeRequested {
    [[NSRunLoop currentRunLoop]
            cancelPerformSelector: @selector(platformWindowWillClose:)
                           target: _delegate
                         argument: self];
    [[NSRunLoop currentRunLoop]
            performSelector: @selector(platformWindowWillClose:)
                     target: _delegate
                   argument: self
                      order: 0
                      modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
                                                        NSEventTrackingRunLoopMode, nil]];
}

// The window of the window system, for -[NSWindow windowRef]
- (CGSWindow *) cgsWindow {
    return _cgsWindow;
}

@end
