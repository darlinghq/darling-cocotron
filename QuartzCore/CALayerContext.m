#import "CARetire.h"
#import "CALayerDrawnMask.h"
#import <CoreGraphics/CGSDrawnMask.h>
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSString.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CARenderer.h>
#import <QuartzCore/CAOpenGLLayer.h>
#import "CALayerInternal.h"
#import "CAAnimationInternal.h"
#import <OpenGL/CGLInternal.h>
#include <math.h>

#ifndef __ppc__ // no Metal on ppc
#import <QuartzCore/CAMetalLayer.h>

// The methods of CAMetalLayer used here. They are implemented for every
// CAMetalLayer, including subclasses, in QuartzCore's Objective-C++ code.
@interface CAMetalLayer (ContextPrivate)
- (BOOL) hasQueuedDrawables;
- (void) prepareRender;
- (void) _finishMetalPresent: (BOOL)displayed;
- (void) _dropQueuedMetalPresents;
- (void) _setHiddenDrawableRefreshRate: (uint32_t)millihertz;
@end

static void setHiddenMetalRefreshRate(CALayer *layer, uint32_t millihertz) {
    if ([layer isKindOfClass: [CAMetalLayer class]] &&
        [layer respondsToSelector: @selector(_setHiddenDrawableRefreshRate:)])
        [(CAMetalLayer *)layer _setHiddenDrawableRefreshRate: millihertz];
    CALayer *mask = layer.mask;
    if (mask)
        setHiddenMetalRefreshRate(mask, millihertz);
    for (CALayer *child in layer.sublayers)
        setHiddenMetalRefreshRate(child, millihertz);
}

static void finishMetalPresents(CALayer *layer, BOOL displayed, BOOL dropQueued) {
    // A presented handler can replace the layer tree during this walk.
    NSArray *children = [layer.sublayers retain];
    CALayer *mask = [layer.mask retain];
    @try {
        if ([layer isKindOfClass: [CAMetalLayer class]]) {
            CAMetalLayer *metal = (CAMetalLayer *)layer;
            if (dropQueued && [metal respondsToSelector: @selector(_dropQueuedMetalPresents)])
                [metal _dropQueuedMetalPresents];
            else if ([metal respondsToSelector: @selector(_finishMetalPresent:)])
                [metal _finishMetalPresent: displayed];
        }
        for (CALayer *child in children)
            finishMetalPresents(child, displayed, dropQueued);
        if (mask)
            finishMetalPresents(mask, displayed, dropQueued);
    } @finally {
        [children release];
        [mask release];
    }
}
#endif /* __ppc__ */

// A layer can be given its EDR property before the view has a native surface,
// and a context can be given a new surface while its tree is already set up.
static void UpdateSubwindowEDRContent(CALayer *layer, CGSubWindow *subwindow) {
    if ([layer isKindOfClass: [CAOpenGLLayer class]]) {
        CAOpenGLLayer *gl = (CAOpenGLLayer *) layer;
        if ([subwindow respondsToSelector: @selector(setWantsExtendedDynamicRangeContent:forLayer:)])
            [subwindow setWantsExtendedDynamicRangeContent: [gl wantsExtendedDynamicRangeContent]
                                                  forLayer: layer];
    }
    for (CALayer *child in [layer sublayers])
        UpdateSubwindowEDRContent(child, subwindow);
}

@implementation CALayerContext

@synthesize glContext = _glContext;

- initWithFrame: (CGRect) rect {
    self = [super init];
    if (self == nil)
        return nil;

    CGLError error;

    // The layers are blended with the window beneath the subwindow, so its buffers need an alpha channel: on
    // Wayland a pixel format without one gets XRGB buffers, which the compositor shows opaque (black where
    // the layers draw nothing).
    // Test: tests/appkit-layer-backed-transparency.m
    CGLPixelFormatAttribute attributes[4] = {
            // the layers are drawn to the back buffer, which the flush swaps
            kCGLPFADoubleBuffer,
            kCGLPFAAlphaSize,
            (CGLPixelFormatAttribute) 8,
            0,
    };
    GLint numberOfVirtualScreens;

    error = CGLChoosePixelFormat(attributes, &_pixelFormat, &numberOfVirtualScreens);
    if (error != kCGLNoError) {
        NSLog(@"CGLChoosePixelFormat failed with %d", error);
        [self release];
        return nil;
    }

    if ((error = CGLCreateContext(_pixelFormat, NULL, &_glContext)) !=
        kCGLNoError) {
        NSLog(@"CGLCreateContext failed with %d in %s %d", error, __FILE__,
              __LINE__);
        [self release];
        return nil;
    }

    [self _updateSurfaceOpacity: nil];

    _frame = rect;
    _clipRect = CGRectInfinite;
    [self _drawWholeFrames: 1];
    _capturedRect = CGRectNull;
    _deleteTextureIds = [[NSMutableArray alloc] init];
    _swapInterval = -1;

    _renderer = [[CARenderer rendererWithCGLContext: _glContext
                                            options: nil] retain];

    return self;
}

// The window system blends what the context draws with what is below, unless the root layer is sure to fill the
// surface. -isOpaque alone does not say so: such a layer may draw nothing (yet), and macOS then shows what is below.
// The surface of a context is opaque by default, but only some EGL drivers can enforce that
// (EGL_EXT_present_opaque): with them the parts that no layer draws were black.
// Tests: tests/quartzcore-layer-context-opacity.m, tests/appkit-layer-backed-transparency.m
- (void) _updateSurfaceOpacity: (CALayer *) root {
    CGColorRef background = [root backgroundColor];
    GLint wanted = [root isOpaque] && background != NULL && CGColorGetAlpha(background) >= 1 && ![root isHidden] &&
                   [root opacity] >= 1 && [root cornerRadius] == 0 && [root mask] == nil;
    GLint opacity = -1;
    CGLGetParameter(_glContext, kCGLCPSurfaceOpacity, &opacity);
    if (opacity != wanted)
        CGLSetParameter(_glContext, kCGLCPSurfaceOpacity, &wanted);
}

- (void) dealloc {
    [_timer invalidate];
    [_timer release];
    // Layers can outlive their context. Clear the borrowed pointer while the
    // context can still receive texture-cleanup requests from _setContext:.
    if ([_layer _context] == self)
        [_layer _setContext: nil];
    [[NSNotificationCenter defaultCenter] removeObserver: self];
    free(_drawnMask); // its GL objects go with the context
    [_renderer release];
    [_deleteTextureIds release];
    CGLReleaseContext(_glContext);
    CGLReleasePixelFormat(_pixelFormat);
    if (_cglWindow != NULL && _ownsCglWindow)
        CGLDestroyWindow(_cglWindow);
    // The subwindow can outlive the context (it may still be in an
    // autorelease pool); it must not keep covering the window meanwhile.
    [_subwindow hide];
    [_subwindow release];
    [_layer release];
    [super dealloc];
}

// A frame is normally drawn only where it differs from what the back buffer holds, see -_renderChangesInRect:.... This is
// for what the renderer cannot see in the layers: the contents of the surface went, or are in doubt.
- (void) _drawWholeFrames: (int) count {
    // Any thread asks; the pass, on another one, counts down.
    @synchronized(self) {
        if (_wholeFrames < count)
            _wholeFrames = count;
        _wholeFramesAsked++;
    }
}

- (void) setFrame: (CGRect) rect {
    // The window system may resize the surface now or during one of the next frames.
    if (!CGRectEqualToRect(rect, _frame))
        [self _drawWholeFrames: 3];
    _frame = rect;
    [_subwindow setFrame: _frame];

    // The tree may have been set up before there was anything to draw it on.
    if (_layer != nil && _cglWindow != NULL)
        [self startTimerIfNeeded];
}

- (void) setClipRect: (CGRect) clip {
    if (CGRectEqualToRect(clip, _clipRect))
        return;
    _clipRect = clip;
    [_subwindow setClipRect: _clipRect];
    [self _drawWholeFrames: 1];

    // The crop applies with the next frame.
    if (_layer != nil && _cglWindow != NULL)
        [self startTimerIfNeeded];
}

- (void) setLayer: (CALayer *) layer {
    layer = [layer retain];
    // Keep self-assignment intact, and do not detach a root that has already
    // been rebound to another context while this one still retains it.
    if (_layer != layer && [_layer _context] == self)
        [_layer _setContext: nil];
    [_layer release];
    _layer = layer;
    [self _drawWholeFrames: 1];

    [_layer _setContext: self];
    [_renderer setLayer: layer];
    if (_subwindow != nil)
        UpdateSubwindowEDRContent(_layer, _subwindow);
    // Show the new tree even if nothing in it changes afterwards.
    if (_layer != nil)
        [self startTimerIfNeeded];
}

// A transparent or hidden root layer still has a native child window.
- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
#ifndef __ppc__
    uint32_t rate = 0;
    if (hidden) {
        if ([_subwindow respondsToSelector: @selector(refreshMillihertz)])
            rate = [_subwindow refreshMillihertz];
        if (rate == 0)
            rate = 60000;
    }
    if (__atomic_exchange_n(&_hiddenMetalRefreshRate, rate, __ATOMIC_RELAXED) != rate)
        setHiddenMetalRefreshRate(_layer, rate);
#endif
    if (hidden) {
        [_subwindow hide];
    } else {
        [_subwindow show];
        [self _drawWholeFrames: 1];
        // Nothing was drawn while it was hidden.
        if (_layer != nil)
            [self startTimerIfNeeded];
    }
}

- (uint32_t) hiddenMetalRefreshRate {
    return __atomic_load_n(&_hiddenMetalRefreshRate, __ATOMIC_RELAXED);
}

// The pixels beneath the subwindow were redrawn: the layers blend with them again.
- (void) backdropDidChange: (NSNotification *) note {
    if (_layer != nil)
        [self startTimerIfNeeded];
}

// The window system lost pixels of the subwindow that had been presented.
- (void) contentsWereLost: (NSNotification *) note {
    [self _drawWholeFrames: 1];
    if (_layer != nil)
        [self startTimerIfNeeded];
}

- (CGSubWindow*) subwindow
{
    return _subwindow;
}

- (CALayer*) layer
{
    return _layer;
}

- (void) setSubwindow: (CGSubWindow*) subwindow
{
    CGSubWindow* oldSubwindow = _subwindow;

    if (_cglWindow && _ownsCglWindow) {
        CGLDestroyWindow(_cglWindow);
    }

    [[NSNotificationCenter defaultCenter] removeObserver: self
                                                    name: CGSubWindowBackdropDidChangeNotification
                                                  object: oldSubwindow];
    [[NSNotificationCenter defaultCenter] removeObserver: self
                                                    name: CGSubWindowContentsWereLostNotification
                                                  object: oldSubwindow];
    _subwindow = [subwindow retain];
    [self _drawWholeFrames: 1];
    _capturedRect = CGRectNull;
    if (_subwindow != nil)
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(contentsWereLost:)
                                                     name: CGSubWindowContentsWereLostNotification
                                                   object: _subwindow];
    if (_subwindow != nil)
        [[NSNotificationCenter defaultCenter] addObserver: self
                                                 selector: @selector(backdropDidChange:)
                                                     name: CGSubWindowBackdropDidChangeNotification
                                                   object: _subwindow];
    _cglWindow = CGLGetWindowForContext(_glContext, [_subwindow nativeWindow]);
    _ownsCglWindow = _cglWindow != NULL;
    _swapInterval = -1;
    _drawnSinceSwap = NO;

    [_subwindow setClipRect: _clipRect];
    [_subwindow ownerTellsDrawnMask];
    [_subwindow show];

    // As in -dealloc: a replaced subwindow is no longer drawn into.
    if (oldSubwindow != _subwindow)
        [oldSubwindow hide];
    [oldSubwindow release];

    [_subwindow setFrame: _frame];
    if (_subwindow != nil)
        UpdateSubwindowEDRContent(_layer, _subwindow);
}

- (void) invalidate {
    [_timer invalidate];
    [_timer release];
    _timer = nil;
}

// A Metal layer is usually installed as some view's layer, and every view below
// the topmost layer-backed one in a window contributes a sublayer, so the Metal
// layer is rarely the context's root. Preparing only the root left a nested one
// with whatever _setContext: allocated, whose contents glTextureStorage2D leaves
// undefined, which the self-draw hook then composited verbatim.
//
// Only a CAMetalLayer needs this, and for one with an empty queue
// -prepareRender is a lock and an @synchronized, no GL work. The drawable pool
// and its fd export live in -recreateDrawables, which only the property setters
// call, so walking the tree cannot repeat that per frame.
- (void) prepareMetalLayersInLayerTree: (CALayer *) layer {

#ifndef __ppc__ // no Metal on ppc
    if ([layer isKindOfClass: [CAMetalLayer class]]) {
        CAMetalLayer* mtl = (CAMetalLayer*)layer;
        [mtl prepareRender];
    }
#endif /* __ppc__ */

    for (CALayer *child in layer.sublayers)
        [self prepareMetalLayersInLayerTree: child];
}

static GLint metalLayerSwapInterval(CALayer *layer);

// A tree with Metal layers that covers a borderless window may present in the
// window's own drawable (see -[CGSubWindow sharedCGLWindow]); switch to it, or
// back to the subwindow's, as that changes.
- (void) updateDrawable {
    if (_subwindow == nil)
        return;

    GLint interval = _layer != nil ? metalLayerSwapInterval(_layer) : -1;
    [_subwindow setAllowsParentDrawable: interval >= 0];
    [_subwindow setSyncsToDisplay: interval != 0];
    void *shared = [_subwindow sharedCGLWindow];

    if (shared != NULL ? (_cglWindow == shared && !_ownsCglWindow)
                       : (_cglWindow != NULL && _ownsCglWindow))
        return;

    // Detach from the old drawable before it can be destroyed.
    if (CGLGetCurrentContext() == _glContext)
        CGLSetCurrentContext(NULL);
    if (_cglWindow != NULL && _ownsCglWindow)
        CGLDestroyWindow(_cglWindow);

    if (shared != NULL) {
        _cglWindow = shared;
        _ownsCglWindow = NO;
    } else {
        _cglWindow = CGLGetWindowForContext(_glContext, [_subwindow nativeWindow]);
        _ownsCglWindow = _cglWindow != NULL;
    }
    // The swap interval and what was drawn belong to the drawable.
    [self _drawWholeFrames: 1];
    _swapInterval = -1;
    _drawnSinceSwap = NO;
}

// The largest drawable dimension, in pixels, that the layer context renders.
#define MAX_DRAWABLE_DIMENSION 16384

// Sizes a drawable of the given size in points: the whole-point size used for
// the projection, and the size in pixels for the viewport. The pixel size is the
// one the subwindow reports for its allocation when it reports one, since
// repeating the multiplication by the scale here could round differently and
// leave an edge of the drawable stale; otherwise it follows from the
// subwindow's backing scale. Returns NO when the size or scale is unusable.
static BOOL drawableSizes(CGSubWindow *subwindow, CGSize size, GLint *width,
                          GLint *height, GLsizei *pixelWidth, GLsizei *pixelHeight)
{
    if (!isfinite(size.width) || !isfinite(size.height) || size.width <= 0 ||
        size.height <= 0 || size.width > MAX_DRAWABLE_DIMENSION ||
        size.height > MAX_DRAWABLE_DIMENSION)
        return NO;

    CGSize pixels = [subwindow drawablePixelSize];
    if (CGSizeEqualToSize(pixels, CGSizeZero)) {
        CGFloat scale = [subwindow backingScaleFactor];
        if (!isfinite(scale) || scale <= 0 ||
            ceil(size.width) * scale > MAX_DRAWABLE_DIMENSION ||
            ceil(size.height) * scale > MAX_DRAWABLE_DIMENSION)
            return NO;
        pixels = CGSizeMake(floor(ceil(size.width) * scale),
                            floor(ceil(size.height) * scale));
    } else if (!isfinite(pixels.width) || !isfinite(pixels.height) ||
               pixels.width < 1 || pixels.height < 1 ||
               pixels.width > MAX_DRAWABLE_DIMENSION ||
               pixels.height > MAX_DRAWABLE_DIMENSION ||
               floor(pixels.width) != pixels.width ||
               floor(pixels.height) != pixels.height) {
        return NO;
    }

    *width = ceil(size.width);
    *height = ceil(size.height);
    *pixelWidth = pixels.width;
    *pixelHeight = pixels.height;
    return YES;
}

// A pass runs app code (presented handlers, layout, delegates). If that code asks
// for another pass, for example through -[CAMetalLayer nextDrawable] on the main
// thread, a nested composite and buffer swap in the middle of this one would
// corrupt the frame. Another thread that draws the view can come here at any time too,
// and OpenGL does not allow two threads to use one context at the same time. So every use
// of the context is a pass: drawing (timer, NSView display, nextDrawable), changing the
// drawable, and the swap. Nothing waits for a pass, as that could wait for the program.
// What is refused is drawn and shown by the timer, except inside a drawing pass of the same
// thread: its frame is still to come, and a layer that displays its view would never stop.
- (BOOL) _beginPassThatDraws: (BOOL) draws {
    pthread_t holder = NULL;
    if (__atomic_compare_exchange_n(&_passThread, &holder, pthread_self(), NO, __ATOMIC_ACQUIRE, __ATOMIC_RELAXED)) {
        _passDraws = draws;
        return YES;
    }
    if (holder != pthread_self() || !_passDraws)
        [self startTimerIfNeeded];
    return NO;
}

- (void) _endPass {
    __atomic_store_n(&_passThread, NULL, __ATOMIC_RELEASE);
}

- (BOOL) _isInPass {
    return __atomic_load_n(&_passThread, __ATOMIC_RELAXED) != NULL;
}

- (void) renderLayer: (CALayer *) layer {
    if (![self _beginPassThatDraws: YES])
        return;
    @try {
        [self renderLayerTree: layer];
    } @finally {
        [self _endPass];
    }
}

// Returns NO while the GPU is not done. The context is current.
- (BOOL) _readDrawnMaskBeforeSwap: (BOOL) swapFollows {
    if (!CALayerDrawnMaskPending(_drawnMask))
        return YES;
    if (!CALayerDrawnMaskReady(_drawnMask))
        return NO;
    const uint8_t *mask = CALayerDrawnMaskMap(_drawnMask);
    [_subwindow setDrawnMask: mask
                        cell: _drawnMask->cell
                drawableSize: CGSizeMake(_drawnMask->width, _drawnMask->height)
                 swapFollows: swapFollows];
    CALayerDrawnMaskUnmap(_drawnMask);
    return YES;
}

// Gives the subwindow the mask of the frame before, if the GPU is done with it, and asks for that of the frame just drawn.
// There is one mask at a time, with a pause after it: the timer comes back for the frame that got none. Nothing waits for
// the GPU here, unless the subwindow is cut to the mask: then the frame and its outline belong together. Only the main
// thread does this, and only within a pass: that the context is current here would not keep another thread from using it
// between two commands.
- (void) _updateDrawnMaskOfSize: (CGSize) size scale: (CGFloat) scale {
    const CFTimeInterval start = CACurrentMediaTime();
    const BOOL cut = [_subwindow isCutToDrawnMask];
    if (cut && CALayerDrawnMaskPending(_drawnMask))
        CALayerDrawnMaskWait(_drawnMask);
    _drawnMaskMissed = ![self _readDrawnMaskBeforeSwap: YES] || (start < _drawnMaskPause && ![_subwindow waitsForDrawnMask]);
    if (_drawnMaskMissed)
        return;
    GLint opaque = 0;
    CGLGetParameter(_glContext, kCGLCPSurfaceOpacity, &opaque);
    BOOL started = NO;
    if (!opaque) {
        const int cell = cut ? 1 : (int) fmax(1, lround(kCGSDrawnCellPoints * scale));
        started = CALayerDrawnMaskStart(&_drawnMask, (int) size.width, (int) size.height, cell);
    }
    if (!started)
        [_subwindow setDrawnMask: NULL cell: 1 drawableSize: size swapFollows: YES];
    if (opaque)
        return;
    if (started && cut) {
        CALayerDrawnMaskWait(_drawnMask);
        [self _readDrawnMaskBeforeSwap: YES];
    }
    const CFTimeInterval now = CACurrentMediaTime();
    // A frame without its outline shows black where it is transparent: no pause after a mask that took little of a frame's time.
    const BOOL quick = cut && fmin(now - start, _drawnMaskTook) < .004;
    const double pause = CGSDrawnMaskPause(now - start, &_drawnMaskTook);
    _drawnMaskPause = quick ? 0 : now + pause;
}

- (void) renderLayerTree: (CALayer *) layer {
    // A backend that presents on its own thread cannot be rendered into from
    // another one.
    if ([_subwindow requiresMainThreadPresentation] && ![NSThread isMainThread])
        return;

    GLint width, height;
    GLsizei pixelWidth, pixelHeight;
    if (!drawableSizes(_subwindow, _frame.size, &width, &height, &pixelWidth,
                       &pixelHeight))
        return;

    // The application's own context is current on this thread when a view
    // displays; give it back afterwards, also when nothing was current or the
    // tree's drawing raises.
    CGLContextObj previous = CGLGetCurrentContext();

    if (CGLContextMakeCurrentAndAttachToWindow(_glContext, _cglWindow) != kCGLNoError)
        return;

    BOOL drawn = NO;
    @try {
        // The context is current: a change makes its window surface again.
        [self _updateSurfaceOpacity: layer];

        // A context's draw and read buffers start out as NONE when it is first
        // made current without a window surface, and a Metal layer does that to
        // create its drawables. Attaching the window later does not change them,
        // so select the window's back buffer, which the flush swaps.
        glDrawBuffer(GL_BACK);
        glReadBuffer(GL_BACK);

        const CGRect rect = CGRectMake(0, 0, width, height);
        BOOL backdropReplaced = [self _prepareLayerTree: layer
                                                 inRect: rect
                                            pixelsWidth: pixelWidth
                                           pixelsHeight: pixelHeight
                                            topRowFirst: NO];
        [self _renderChangesInRect: rect
                       pixelsWidth: pixelWidth
                      pixelsHeight: pixelHeight
                  backdropReplaced: backdropReplaced];
        _drawnSinceSwap = YES;
        drawn = YES;
        [self _captureBackdropPixelsWithHeight: pixelHeight];
        if ([NSThread isMainThread] && [_subwindow wantsDrawnMask])
            [self _updateDrawnMaskOfSize: CGSizeMake(pixelWidth, pixelHeight) scale: (CGFloat) pixelWidth / width];
    } @finally {
        // What a frame given up half way changed is not known any more.
        if (!drawn)
            [self _drawWholeFrames: 1];
        if (previous != _glContext)
            CGLSetCurrentContext(previous);
    }
}

static CGRect joinedDamage(CGRect a, CGRect b) {
    if (CGRectIsInfinite(a) || CGRectIsInfinite(b))
        return CGRectInfinite;
    return CGRectUnion(a, b);
}

// The pixels that a part of rect touches, with some to spare for the rounding, from the lower left corner: x, y, width
// and height. The width is 0 when there are none.
static void pixelsOfPart(CGRect part, CGRect rect, GLsizei pixelsWidth, GLsizei pixelsHeight, GLint box[4]) {
    box[0] = box[1] = box[2] = box[3] = 0;
    part = CGRectIntersection(part, rect);
    if (CGRectIsEmpty(part))
        return;
    const double sx = pixelsWidth / (double) rect.size.width, sy = pixelsHeight / (double) rect.size.height;
    const double left = fmax(floor((CGRectGetMinX(part) - CGRectGetMinX(rect)) * sx) - 2, 0);
    const double bottom = fmax(floor((CGRectGetMinY(part) - CGRectGetMinY(rect)) * sy) - 2, 0);
    const double right = fmin(ceil((CGRectGetMaxX(part) - CGRectGetMinX(rect)) * sx) + 2, pixelsWidth);
    const double top = fmin(ceil((CGRectGetMaxY(part) - CGRectGetMinY(rect)) * sy) + 2, pixelsHeight);
    box[0] = left;
    box[1] = bottom;
    box[2] = right - left;
    box[3] = top - bottom;
}

// Draws the prepared layer tree where the back buffer does not hold what it shows. The buffer has the frame drawn last
// if that was not swapped yet, and otherwise one of the frames before, as old as EGL says. Whenever that is not
// known, or anything but the layers changed, the whole frame is drawn. The layers are laid out and displayed the same
// way in all cases, and the pixels are those of a whole frame.
// Test: tests/quartzcore-partial-frames.m, tests/quartzcore-window-partial-frames.m
- (void) _renderChangesInRect: (CGRect) rect
                  pixelsWidth: (GLsizei) pixelsWidth
                 pixelsHeight: (GLsizei) pixelsHeight
             backdropReplaced: (BOOL) backdropReplaced
{
    const CGFloat sx = pixelsWidth / rect.size.width, sy = pixelsHeight / rect.size.height;
    CGRect damage = [_renderer _prepareFrameInRect: rect pixelsPerPoint: fmax(sx, sy)];
    if (backdropReplaced) {
        // In pixels from the upper left corner
        CGRect part = [_subwindow backdropImageDamage];
        if (!CGRectIsNull(part) && !CGRectIsInfinite(part))
            part = CGRectMake(part.origin.x / sx, CGRectGetMaxY(rect) - CGRectGetMaxY(part) / sy,
                              part.size.width / sx, part.size.height / sy);
        damage = joinedDamage(damage, part);
    }
    damage = [_renderer _spreadThroughBackdrops: damage];

    // The program was called for the layout, so all that can have changed meanwhile is looked at from here on.
    GLint surface[2];
    const GLint age = _CGLGetBackBufferAge(_glContext, &surface[0], &surface[1]);
    // A surface of another size than the viewport is about to be resized, and loses its pixels then.
    if (!_ownsCglWindow || surface[0] != pixelsWidth || surface[1] != pixelsHeight || surface[0] != _surfaceSize[0] ||
        surface[1] != _surfaceSize[1] || pixelsWidth != _viewportSize[0] || pixelsHeight != _viewportSize[1])
        [self _drawWholeFrames: 2];
    if (!CGRectEqualToRect(rect, _projectedRect) || !CGRectEqualToRect([_subwindow backdropCaptureRect], _capturedRect))
        [self _drawWholeFrames: 1];
    _surfaceSize[0] = surface[0];
    _surfaceSize[1] = surface[1];
    _viewportSize[0] = pixelsWidth;
    _viewportSize[1] = pixelsHeight;
    _projectedRect = rect;

    @synchronized(self) {
        if (_wholeFrames > 0)
            damage = CGRectInfinite;
        _wholeFramesSeen = _wholeFramesAsked;
    }
    CGRect missing = damage;
    if (!_drawnSinceSwap) {
        _damageSinceSwap = CGRectNull;
        const int kept = sizeof(_swappedDamage) / sizeof(_swappedDamage[0]);
        if (age < 1 || age > kept + 1)
            missing = CGRectInfinite;
        for (int i = 0; i < age - 1 && i < kept; i++)
            missing = joinedDamage(missing, _swappedDamage[i]);
        missing = [_renderer _spreadThroughBackdrops: missing];
    }
    _damageSinceSwap = joinedDamage(_damageSinceSwap, damage);

    GLint box[4];
    pixelsOfPart(missing, rect, pixelsWidth, pixelsHeight, box);
    if (CGRectIsInfinite(missing) || (double) box[2] * box[3] > 0.75 * pixelsWidth * pixelsHeight) {
        [_renderer render];
        return;
    }
    if (box[2] <= 0 || box[3] <= 0) {
        [_renderer _skipPreparedFrame];
        return;
    }
    glScissor(box[0], box[1], box[2], box[3]);
    glEnable(GL_SCISSOR_TEST);
    @try {
        [_renderer _renderPreparedRect: CGRectMake(CGRectGetMinX(rect) + (box[0] - 1) / sx,
                                                   CGRectGetMinY(rect) + (box[1] - 1) / sy,
                                                   (box[2] + 2) / sx, (box[3] + 2) / sy)];
    } @finally {
        glDisable(GL_SCISSOR_TEST);
    }
}

// The mask of the last frame, when no other follows. Returns whether the timer is still needed for it.
- (BOOL) _finishDrawnMask {
    if (_cglWindow == NULL || ![_subwindow wantsDrawnMask]) {
        _drawnMaskMissed = NO;
        return NO;
    }
    if ([self _isInPass] || ![self _beginPassThatDraws: NO])
        return YES;
    BOOL waits = YES;
    CGLContextObj previous = CGLGetCurrentContext();
    @try {
        if (CGLContextMakeCurrentAndAttachToWindow(_glContext, _cglWindow) == kCGLNoError)
            waits = ![self _readDrawnMaskBeforeSwap: NO];
    } @finally {
        if (previous != _glContext)
            CGLSetCurrentContext(previous);
        [self _endPass];
    }
    return waits;
}

// After a frame that another thread drew, which has no mask: the timer draws it again for that, unless the main thread draws
// one first. While the other thread goes on that is at most ten times a second.
- (void) _drawnByOtherThread {
    if (!_drawnMaskMissed)
        _drawnMaskRedraw = CACurrentMediaTime() + .1;
    _drawnMaskMissed = YES;
    [self _startTimerForDrawnMask];
}

- (BOOL) _drawnMaskIsDue {
    // The window can have stopped asking for masks since the last one was missed.
    return [_subwindow wantsDrawnMask] && (_drawnMaskMissed || CALayerDrawnMaskPending(_drawnMask));
}

// Reads back, from the frame just drawn, what the subwindows above this one show over it (see
// -[CGSubWindow backdropCaptureRect]).
- (void) _captureBackdropPixelsWithHeight: (GLsizei) pixelHeight {
    CGRect rect = [_subwindow backdropCaptureRect];
    _capturedRect = rect;
    if (CGRectIsNull(rect) || CGRectIsEmpty(rect))
        return;
    size_t width = (size_t) rect.size.width, height = (size_t) rect.size.height;
    size_t bytesPerRow = width * 4;
    uint8_t *pixels = malloc(bytesPerRow * height);
    uint8_t *row = malloc(bytesPerRow);
    if (pixels != NULL && row != NULL) {
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        glReadPixels((GLint) rect.origin.x, pixelHeight - (GLint) CGRectGetMaxY(rect), (GLsizei) width,
                     (GLsizei) height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        // GL gives the bottom row first.
        for (size_t top = 0, bottom = height - 1; top < bottom; top++, bottom--) {
            memcpy(row, pixels + top * bytesPerRow, bytesPerRow);
            memcpy(pixels + top * bytesPerRow, pixels + bottom * bytesPerRow, bytesPerRow);
            memcpy(pixels + bottom * bytesPerRow, row, bytesPerRow);
        }
        [_subwindow setBackdropPixels: pixels bytesPerRow: bytesPerRow inRect: rect];
    }
    free(row);
    free(pixels);
}

- (void) _drawLayerTree: (CALayer *) layer
                 inRect: (CGRect) rect
            topRowFirst: (BOOL) topRowFirst
{
    [self _prepareLayerTree: layer
                     inRect: rect
                pixelsWidth: (GLsizei) rect.size.width
               pixelsHeight: (GLsizei) rect.size.height
                topRowFirst: topRowFirst];
    [_renderer render];
}

// Sets up what the renderer needs to draw the tree. The projection covers rect, in the coordinates of the tree's root
// layer's superlayer, and the viewport the given number of pixels, which differs from it on a scaled drawable. Returns
// whether the image of what is beneath the subwindow is another one than for the last frame.
- (BOOL) _prepareLayerTree: (CALayer *) layer
                    inRect: (CGRect) rect
               pixelsWidth: (GLsizei) pixelsWidth
              pixelsHeight: (GLsizei) pixelsHeight
               topRowFirst: (BOOL) topRowFirst
{
    glEnable(GL_DEPTH_TEST);
    glShadeModel(GL_SMOOTH);

    glViewport(0, 0, pixelsWidth, pixelsHeight);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    // Framebuffer row 0 is the bottom of the picture on a window. Pixels read
    // back into memory whose first row is the top are drawn upside down.
    if (topRowFirst)
        glOrtho(CGRectGetMinX(rect), CGRectGetMaxX(rect),
                CGRectGetMaxY(rect), CGRectGetMinY(rect), -1, 1);
    else
        glOrtho(CGRectGetMinX(rect), CGRectGetMaxX(rect),
                CGRectGetMinY(rect), CGRectGetMaxY(rect), -1, 1);

    NSArray *deleted;
    @synchronized(_deleteTextureIds) {
        deleted = [[_deleteTextureIds copy] autorelease];
        [_deleteTextureIds removeAllObjects];
    }
    NSUInteger deleteCount = [deleted count];
    if (deleteCount > 0) {
        GLuint deleteIds[deleteCount];
        GLsizei i = 0;

        for (NSNumber *number in deleted)
            deleteIds[i++] = [number unsignedIntValue];
        glDeleteTextures(i, deleteIds);
    }

    [self prepareMetalLayersInLayerTree: layer];

    // A subwindow that cannot blend with its parent supplies what is beneath it.
    // The frame starts transparent also with a backdrop: that of a window that is
    // not opaque has transparent parts, and what is behind the window shows there.
    CGImageRef backdrop = [_subwindow createBackdropImage];
    BOOL replaced = [_renderer _setBackdropImage: backdrop];
    [_renderer _setClearsToTransparent: YES];
    CGImageRelease(backdrop);
    return replaced;
}

- (void) render {
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [self _renderFrame];
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }
}

- (void) _renderFrame {
    if (![self _beginPassThatDraws: NO])
        return;
    @try {
        [self updateDrawable];
    } @finally {
        [self _endPass];
    }
    // Without a window surface, attaching would leave the context without a
    // drawable and the tree would be drawn into nothing.
    if (_layer == nil)
        return;
    if (_cglWindow == NULL) {
#ifndef __ppc__
        finishMetalPresents(_layer, NO, YES);
#endif
        return;
    }
    [self renderLayer: _layer];
}

BOOL CALayerWantsEveryFrame(CALayer *layer) {
    // A Metal layer's frames arrive as presents from the app rather than as
    // layer-tree mutations, so the tree stays animation-free between them and the
    // animation check alone stops the timer after every present, costing a fresh
    // timer and its first 1/60s delay each time.
#ifndef __ppc__ // no Metal on ppc
    if ([layer isKindOfClass: [CAMetalLayer class]] &&
        [(CAMetalLayer*)layer hasQueuedDrawables])
        return YES;
#endif /* __ppc__ */
    // An asynchronous OpenGL layer is asked for a new frame every tick; a
    // synchronous one only draws after -setNeedsDisplay, which starts the timer.
    return [layer isKindOfClass: [CAOpenGLLayer class]] &&
           [(CAOpenGLLayer *) layer isAsynchronous];
}

static const CFTimeInterval kFrameInterval = 1.0 / 60.0;

static BOOL layerTreeNeedsAnotherFrame(CALayer *layer) {
    if (layer == nil)
        return NO;
    if ([layer _hasActiveAnimations] || CALayerWantsEveryFrame(layer))
        return YES;
    CALayer *mask = [layer mask];
    if (mask != nil && mask != layer && layerTreeNeedsAnotherFrame(mask))
        return YES;
    for (CALayer *child in layer.sublayers)
        if (layerTreeNeedsAnotherFrame(child))
            return YES;
    return NO;
}

// -[CAMetalLayer nextDrawable] on the main thread runs this to get a drawable back, in the
// middle of whatever the caller is doing (often its own -displayLayer: or a frame of a
// renderer that is not reentrant). On macOS the call only waits: it never lays out or
// displays layers, so no delegate is called back from inside it. The pass therefore only
// composites the tree as it is; the layers that need display are displayed by the next
// regular pass.
- (BOOL) renderPendingPresents {
    if ([self _isInPass] || _hidden || ![NSThread isMainThread])
        return NO;

    [_renderer _setCompositesOnly: YES];
    @try {
        [self render];
    } @finally {
        [_renderer _setCompositesOnly: NO];
    }
    [self flush];
    return YES;
}

// The walks over the tree here read it like a frame does.
- (void) timer: (NSTimer *) timer {
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [self _timerFired];
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }
}

- (void) _timerFired {
    // Nothing is drawn or presented for a hidden context; showing it again
    // starts the timer.
    if (_hidden) {
        _renderRequested = NO;
        [_timer invalidate];
        [_timer release];
        _timer = nil;
#ifndef __ppc__
        finishMetalPresents(_layer, NO, YES);
#endif
        return;
    }
    if (_drawnMaskOnly && !_renderRequested && CACurrentMediaTime() < _nextStep) {
        if ([self _finishDrawnMask] ||
            (_drawnMaskMissed && ([self _isInPass] || CACurrentMediaTime() < MAX(_drawnMaskPause, _drawnMaskRedraw))))
            return;
        if (!_drawnMaskMissed) {
            _drawnMaskOnly = NO;
            [self _waitForNextStep];
            return;
        }
    }
    _drawnMaskOnly = NO;
    // Consume requests for this frame before callbacks can request another.
    _renderRequested = NO;
    _timerWaits = NO;
    [_renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];

    CFTimeInterval next = 0;
    @try {
        [self render];
        if (!_renderRequested)
            next = [_renderer _nextStepTime];
    } @finally {
        [_renderer endFrame];
    }

    // Animation frames aren't part of a view display pass, so present them here.
    [self flush];

    // beginFrameAtTime: drops finished animations. Once none are left, the frame
    // just drawn shows the final values: stop until an animation is added again,
    // or until a Metal layer has another present waiting to be composited,
    // or unless callbacks requested a subsequent frame while rendering or presenting this one.
    if (_renderRequested)
        return;
    _nextStep = INFINITY;
    if (layerTreeNeedsAnotherFrame(_layer)) {
        if (!isfinite(next) || next - CACurrentMediaTime() <= kFrameInterval)
            return;
        _nextStep = next;
    }
    if ([self _drawnMaskIsDue])
        _drawnMaskOnly = YES;
    else
        [self _waitForNextStep];
}

// An animation that jumps from value to value (a blinking cursor) shows nothing new before its next
// jump. The timer waits for it unless something else asks for a frame, and ends if there is none.
- (void) _waitForNextStep {
    if (isfinite(_nextStep)) {
        [_timer setFireDate: [NSDate dateWithTimeIntervalSinceNow: _nextStep - CACurrentMediaTime() + 0.001]];
        _timerWaits = YES;
        return;
    }
    [_timer invalidate];
    [_timer release];
    _timer = nil;
}

- (void) startTimerIfNeeded {
    // Metal and OpenGL layers present from arbitrary app threads. A timer scheduled there
    // lands on a run loop that never spins, so the frame is never composited.
    if (![NSThread isMainThread]) {
        [self performSelectorOnMainThread: @selector(startTimerIfNeeded)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSRunLoopCommonModes,
                                             @"NSModalPanelRunLoopMode", nil]];
        return;
    }
    _renderRequested = YES;
    [self _startTimer];
}

- (void) _startTimerForDrawnMask {
    if ((_timer != nil && !_timerWaits) || ![self _drawnMaskIsDue])
        return;
    if (_timer == nil)
        _nextStep = INFINITY;
    _drawnMaskOnly = YES;
    [self _startTimer];
}

- (void) _startTimer {
    if (_timerWaits) {
        _timerWaits = NO;
        [_timer setFireDate: [NSDate dateWithTimeIntervalSinceNow: kFrameInterval]];
    }
    if (_timer == nil) {
        _timer = [[NSTimer timerWithTimeInterval: kFrameInterval
                                          target: self
                                        selector: @selector(timer:)
                                        userInfo: nil
                                         repeats: YES] retain];
        // Common modes keep frames flowing during live resize/drag tracking,
        // and default mode keeps frames flowing during normal event processing.
        [[NSRunLoop mainRunLoop] addTimer: _timer forMode: NSDefaultRunLoopMode];
        [[NSRunLoop mainRunLoop] addTimer: _timer forMode: NSRunLoopCommonModes];
        // The AppKit constant NSModalPanelRunLoopMode is not available to
        // QuartzCore, which sits below AppKit, so its value is spelled out.
        // Frames keep flowing while a modal panel runs its own loop.
        [[NSRunLoop mainRunLoop] addTimer: _timer forMode: @"NSModalPanelRunLoopMode"];
    }
}

- (void) deleteTextureId: (NSNumber *) textureId {
    if (textureId == nil)
        return;
    // also called by a thread that takes a layer out of the tree
    @synchronized(_deleteTextureIds) {
        [_deleteTextureIds addObject: textureId];
    }
}

// The swap interval the Metal layers in a tree ask for: 1 if any of them has
// displaySyncEnabled set, 0 if none has, and -1 for a tree without Metal layers.
static GLint metalLayerSwapInterval(CALayer *layer) {
    GLint interval = -1;
#ifndef __ppc__ // no Metal on ppc
    if ([layer isKindOfClass: [CAMetalLayer class]])
        interval = [(CAMetalLayer *) layer displaySyncEnabled] ? 1 : 0;
#endif /* __ppc__ */
    for (CALayer *child in layer.sublayers) {
        GLint childInterval = metalLayerSwapInterval(child);
        if (childInterval > interval)
            interval = childInterval;
    }
    return interval;
}

- (BOOL) _swapBuffers {
    // The swap applies to the current context's surface. Code run during the
    // frame, such as a Metal layer's present, may have made another context
    // current, so make this one current on its window first.
    CGLContextObj previous = CGLGetCurrentContext();
    if (CGLContextMakeCurrentAndAttachToWindow(_glContext, _cglWindow) != kCGLNoError)
        return NO;

    @try {
        // A Metal layer's frames are synchronized with the display refresh unless
        // its displaySyncEnabled is NO, and they reach the screen through this
        // swap. Other trees keep the context's own setting.
        GLint interval = metalLayerSwapInterval(_layer);
        if (interval >= 0 && interval != _swapInterval &&
            CGLSetParameter(_glContext, kCGLCPSwapInterval, &interval) == kCGLNoError)
            _swapInterval = interval;

        // The swap and whatever the backend does to present it happen together on
        // the thread the backend requires. First pace it to the refresh rate of the
        // output the window is on; 0 means unknown.
        CGLSetDrawableRefreshRate(_glContext,
            [_subwindow respondsToSelector: @selector(refreshMillihertz)]
            ? [_subwindow refreshMillihertz] : 0);
        // The window system needs to update only what changed; a frame like the last one is presented all the same.
        GLint damage[4];
        BOOL whole = CGRectIsInfinite(_damageSinceSwap);
        if (!whole)
            pixelsOfPart(_damageSinceSwap, _projectedRect, _viewportSize[0], _viewportSize[1], damage);
        if (!whole && (damage[2] <= 0 || damage[3] <= 0))
            damage[0] = damage[1] = 0, damage[2] = damage[3] = 1;
        if (_CGLFlushDrawableWithDamage(_glContext, whole ? NULL : damage) != kCGLNoError) {
            [self _drawWholeFrames: 1];
            return NO;
        }
        for (int i = sizeof(_swappedDamage) / sizeof(_swappedDamage[0]) - 1; i > 0; i--)
            _swappedDamage[i] = _swappedDamage[i - 1];
        _swappedDamage[0] = _damageSinceSwap;
        @synchronized(self) {
            // What was asked for since the frame was drawn is for the next one.
            if (_wholeFrames > 0 && whole && _wholeFramesSeen == _wholeFramesAsked)
                _wholeFrames--;
        }
        [_subwindow flush];
        return YES;
    } @finally {
        if (previous != _glContext)
            CGLSetCurrentContext(previous);
    }
}

- (void) flush {
    if (_cglWindow == NULL || _hidden) {
#ifndef __ppc__
        finishMetalPresents(_layer, NO, NO);
#endif
        return;
    }

    // See -renderLayer:.
    if ([_subwindow requiresMainThreadPresentation] && ![NSThread isMainThread])
        return;

    if (![self _beginPassThatDraws: NO])
        return;
    BOOL displayed = NO;
    @try {
        // Another thread's swap may have shown this thread's frame too. The back buffer is undefined after a swap.
        if (!_drawnSinceSwap)
            return;
        _drawnSinceSwap = NO;
        displayed = [self _swapBuffers];
    } @finally {
        [self _endPass];
    }
    if ([NSThread isMainThread])
        [self _startTimerForDrawnMask];
    else if (displayed && [_subwindow wantsDrawnMask])
        [self performSelectorOnMainThread: @selector(_drawnByOtherThread)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSRunLoopCommonModes,
                                             @"NSModalPanelRunLoopMode", nil]];
#ifndef __ppc__
    finishMetalPresents(_layer, displayed, NO);
#endif
}

@end
