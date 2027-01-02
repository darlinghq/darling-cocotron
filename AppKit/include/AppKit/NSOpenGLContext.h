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

#import <AppKit/AppKitIvarLayout.h>
#import <CoreGraphics/CGSubWindow.h>
#import <Foundation/NSObject.h>
// CGLInternal.h is Darling's private CGL, which brings in the window server
// SPI; code built against the SDK gets the public OpenGL API instead.
#ifdef DARLING
#import <OpenGL/CGLInternal.h>
#else
#import <OpenGL/OpenGL.h>
#endif

@class NSOpenGLPixelFormat, NSOpenGLPixelBuffer, NSView, NSWindow;

typedef NS_ENUM(NSInteger, NSOpenGLContextParameter) {
    NSOpenGLContextParameterSwapRectangle = 200,
    NSOpenGLContextParameterSwapRectangleEnable = 201,
    NSOpenGLContextParameterRasterizationEnable = 221,
    NSOpenGLContextParameterSwapInterval = 222,
    NSOpenGLContextParameterSurfaceOrder = 235,
    NSOpenGLContextParameterSurfaceOpacity = 236,
    NSOpenGLContextParameterStateValidation = 301,
};

// Names used before the modern spellings. They are constants of the parameter type (not members of an
// unnamed enum), so that they can be passed where an NSOpenGLContextParameter is expected in C++ as well.
static const NSOpenGLContextParameter NSOpenGLCPSwapRectangle = NSOpenGLContextParameterSwapRectangle;
static const NSOpenGLContextParameter NSOpenGLCPSwapRectangleEnable = NSOpenGLContextParameterSwapRectangleEnable;
static const NSOpenGLContextParameter NSOpenGLCPRasterizationEnable = NSOpenGLContextParameterRasterizationEnable;
static const NSOpenGLContextParameter NSOpenGLCPSwapInterval = NSOpenGLContextParameterSwapInterval;
static const NSOpenGLContextParameter NSOpenGLCPSurfaceOrder = NSOpenGLContextParameterSurfaceOrder;
static const NSOpenGLContextParameter NSOpenGLCPSurfaceOpacity = NSOpenGLContextParameterSurfaceOpacity;
static const NSOpenGLContextParameter NSOpenGLCPStateValidation = NSOpenGLContextParameterStateValidation;

#define _NS_SIDE_NSOpenGLContext 0, 1,
// Legacy ObjC ABI (i386): instance size must stay 0xc, Apple's; the ivars
// before the extras keep their position in the original order. The CGL context
// is the one at offset 8: code written against the original layout reads it
// from there directly (the _contextAuxiliary ivar). Add new state to the
// extra struct (kept in side storage, no room left for a pointer), never as
// an ivar.
@interface NSOpenGLContext : NSObject {
    NSOpenGLPixelFormat *_pixelFormat;
    void *_glContext;
    NS_EXTRA_IVARS_BEGIN(NSOpenGLContext)
        NSView *_view;
        NSWindow *_subwindowWindow;
        CGSubWindow *_subwindow;
        NSOpenGLPixelBuffer *_pixelBuffer;
#ifdef DARLING
        CGLWindowRef _cglWindow;
#else
        void *_cglWindow; // a CGLWindowRef
#endif
        // The id of the surface the drawable is registered as with CoreGraphics (see
        // _CGSAddWindowSurface), 0 while there is no drawable.
        int _surfaceID;
        BOOL _hasPrepared, _drawableAttachmentSucceeded, _presentObserved, _extendedRange;
        int _viewportResetPending;
        int _updatePending; // an update of another thread waits for the main thread
    NS_SIDE_IVARS_END(NSOpenGLContext)
}

+ (NSOpenGLContext *) currentContext;
+ (void) clearCurrentContext;

- initWithFormat: (NSOpenGLPixelFormat *) pixelFormat
        shareContext: (NSOpenGLContext *) shareContext;
- (instancetype) initWithCGLContextObj: (CGLContextObj) context;

- (NSView *) view;
- (NSOpenGLPixelBuffer *) pixelBuffer;
- (unsigned long) pixelBufferCubeMapFace;
- (long) pixelBufferMipMapLevel;
- (void *) CGLContextObj;

- (void) getValues: (GLint *) vals
        forParameter: (NSOpenGLContextParameter) parameter;
- (void) setValues: (const GLint *) vals
        forParameter: (NSOpenGLContextParameter) parameter;
- (void) setView: (NSView *) view;

- (void) makeCurrentContext;

- (int) currentVirtualScreen;
- (void) setCurrentVirtualScreen: (int) screen;
- (void) setFullScreen;
@property(nullable, readonly, strong) NSOpenGLPixelFormat *pixelFormat;
- (void) setOffScreen: (void *) bytes width: (GLsizei) width height: (GLsizei) height rowbytes: (GLint) rowbytes;
- (void) setOffscreen: (void *) bytes
                width: (long) width
               height: (long) height
             rowbytes: (long) rowbytes;
- (void) setPixelBuffer: (NSOpenGLPixelBuffer *) pixelBuffer
                 cubeMapFace: (unsigned long) cubeMapFace
                  mipMapLevel: (long) mipMapLevel
        currentVirtualScreen: (int) screen;
- (void) setTextureImageToPixelBuffer: (NSOpenGLPixelBuffer *) pixelBuffer
                          colorBuffer: (unsigned long) source;

- (void) update;

- (void) clearDrawable;

- (void) copyAttributesFromContext: (NSOpenGLContext *) context
                          withMask: (unsigned long) mask;
- (void) createTexture: (unsigned long) identifier
              fromView: (NSView *) view
        internalFormat: (unsigned long) internalFormat;

- (void) flushBuffer;

@end
