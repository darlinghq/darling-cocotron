#import <CoreGraphics/CGGeometry.h>
#import <Foundation/NSObject.h>
#import <OpenGL/OpenGL.h>
#include <pthread.h>
#import <CoreGraphics/CGSubWindow.h>

struct CALayerDrawnMask;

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
    // What of a frame differs from the one before, in the coordinates of the projection: CGRectNull for nothing and
    // CGRectInfinite for all of it. That of the last frames swapped, the last one first, and of those drawn since.
    CGRect _swappedDamage[3];
    CGRect _damageSinceSwap;
    int _wholeFrames; // so many of the next frames are drawn whole
    unsigned _wholeFramesAsked, _wholeFramesSeen; // how often that was asked for, and until the last frame was drawn
    // Of the last frame drawn: the size of the surface, that of the viewport, the projection
    GLint _surfaceSize[2];
    GLsizei _viewportSize[2];
    CGRect _projectedRect;
    CGRect _capturedRect; // see -_captureBackdropPixelsWithHeight:
    // Where the tree draws something, for a subwindow that wants to know (see -[CGSubWindow wantsDrawnMask]).
    // Only the main thread uses this.
    struct CALayerDrawnMask *_drawnMask; // NULL until one is wanted
    BOOL _drawnMaskMissed; // the frame drawn last has none, because the one before was not read yet or the pause was not over
    CFTimeInterval _drawnMaskPause; // the next one is not asked for before this
    double _drawnMaskTook;          // the last one, in seconds
    CFTimeInterval _drawnMaskRedraw; // a frame of another thread is not drawn again for its mask before this
    BOOL _drawnMaskOnly;   // the timer has nothing to draw, only to read the mask of the last frame
    CFTimeInterval _nextStep; // of an animation that jumps, while the timer waits for it or for the mask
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
