#import <CoreGraphics/CGGeometry.h>
#import <Foundation/NSObject.h>
#import <OpenGL/OpenGL.h>
#include <pthread.h>
#import <CoreGraphics/CGSubWindow.h>

@class CARenderer, CALayer, CGLPixelSurface, NSTimer, NSMutableArray, NSNumber;

@interface CALayerContext : NSObject {
    CGRect _frame;
    CGRect _clipRect;
    CGLPixelFormatObj _pixelFormat;
    CGLContextObj _glContext;
    CALayer *_layer;
    CARenderer *_renderer;

    NSMutableArray *_deleteTextureIds;

    NSTimer *_timer;
    CGSubWindow* _subwindow;
    // The drawable rendered into: the subwindow's own one, which this context
    // created and owns, or the parent window's, which the subwindow lends.
    void* _cglWindow;
    BOOL _ownsCglWindow;
    BOOL _renderRequested;
    BOOL _timerWaits;
    BOOL _hidden;
    uint32_t _hiddenMetalRefreshRate;
    // The swap interval last set for the Metal layers in the tree, or -1.
    GLint _swapInterval;
    pthread_t _passThread; // atomic: the thread in a pass, NULL without one, see -_beginPassThatDraws:
    BOOL _passDraws, _drawnSinceSwap; // belong to the pass
}

@property(readonly) CGLContextObj glContext;

- initWithFrame: (CGRect) rect;

- (void) setFrame: (CGRect) value;
// The part of the frame that shows, in window coordinates; CGRectInfinite (the default) shows all of it.
- (void) setClipRect: (CGRect) clip;
- (void) setLayer: (CALayer *) layer;
- (void) setHidden: (BOOL) hidden;
- (uint32_t) hiddenMetalRefreshRate;
- (void) setSubwindow: (CGSubWindow*) subwindow;
// The native child window the tree is drawn into, and the root of that tree.
- (CGSubWindow*) subwindow;
- (CALayer*) layer;

- (void) invalidate;

- (void) render;

// Composites and presents now, for a caller on the main thread that is waiting for the
// drawables a pass hands back. Returns NO, doing nothing, off the main thread or while a
// pass is already running.
- (BOOL) renderPendingPresents;

- (void) startTimerIfNeeded;

- (void) deleteTextureId: (NSNumber *) textureId;

- (void) flush;

@end
