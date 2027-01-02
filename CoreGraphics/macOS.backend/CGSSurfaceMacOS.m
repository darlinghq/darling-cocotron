/* CoreGraphics macOS backend: a surface of a window of the host.

 Permission is hereby granted, free of charge, to any person obtaining a copy of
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

#import "CGSSurfaceMacOS.h"
#import "CGSWindowMacOS.h"
#include <limits.h>
#include <math.h>
#include <string.h>

static uint32_t clampScalePct(uint32_t pct) {
    if (pct < 50u)
        return 100u;
    if (pct > 400u)
        return 400u;
    return pct;
}

static uint32_t scaledPixels(double pts, uint32_t scalePct) {
    double px = ceil(pts * (double) scalePct / 100.0);
    if (!(px >= 1.0))
        return 1u;
    if (px > 16384.0)
        return 16384u;
    return (uint32_t) px;
}

static BOOL validRect(CGRect r) {
    return isfinite(r.origin.x) && isfinite(r.origin.y) &&
           isfinite(r.size.width) && isfinite(r.size.height) &&
           r.size.width >= 1.0 && r.size.height >= 1.0;
}

static BOOL rectCoversWindow(CGRect framePt, CGSize winSizePt) {
    if (!(winSizePt.width >= 1.0) || !(winSizePt.height >= 1.0))
        return YES;
    return fabs(framePt.origin.x) < 0.5 && fabs(framePt.origin.y) < 0.5 &&
           framePt.size.width >= winSizePt.width - 0.5 &&
           framePt.size.height >= winSizePt.height - 0.5;
}

@interface CGSSurfaceMacOS ()
- (int) presentBytes: (const void *) bytes
               width: (uint32_t) width
              height: (uint32_t) height
         bytesPerRow: (uint32_t) bytesPerRow
              opaque: (uint32_t) opaque;
@end

static int cgsMacOSSurfacePresent(void *ctx, const void *bgra_pixels,
                                  uint32_t width, uint32_t height,
                                  uint32_t bytes_per_row, uint32_t opaque) {
    if (ctx == NULL)
        return 0;
    CGSSurfaceMacOS *surface = (CGSSurfaceMacOS *) ctx;
    return [surface presentBytes: bgra_pixels
                           width: width
                          height: height
                     bytesPerRow: bytes_per_row
                          opaque: opaque];
}

@implementation CGSSurfaceMacOS

- (instancetype) initWithWindow: (CGSWindow *) window surfaceID: (CGSSurfaceID) surfaceID {
    if (![window isKindOfClass: [CGSWindowMacOS class]]) {
        [self release];
        return nil;
    }
    self = [super initWithWindow: window surfaceID: surfaceID];
    if (self == nil)
        return nil;

    pthread_mutex_init(&_lock, NULL);
    pthread_cond_init(&_drainCond, NULL);

    CGRect winRect = CGRectZero;
    [window getRect: &winRect];
    CGSize winSize = CGSizeMake(winRect.size.width >= 1.0 ? winRect.size.width : 1.0,
                                winRect.size.height >= 1.0 ? winRect.size.height : 1.0);
    uint32_t scalePct = clampScalePct((uint32_t) llround([window toplevelBackingScaleFactor] * 100.0));

    _framePt = CGRectMake(0.0, 0.0, winSize.width, winSize.height);
    _windowSizePt = winSize;
    memset(&_surface, 0, sizeof(_surface));
    _surface.magic = CGS_MACOS_SURFACE_MAGIC;
    _surface.version = CGS_MACOS_SURFACE_VERSION;
    _surface.width_px = scaledPixels(winSize.width, scalePct);
    _surface.height_px = scaledPixels(winSize.height, scalePct);
    _surface.scale_pct = scalePct;
    _surface.opaque = 1u;
    _surface.visible = 1u;
    _surface.generation = 1u;
    _surface.present = cgsMacOSSurfacePresent;
    _surface.ctx = self;
    [self _boundsDidChange: _framePt];
    return self;
}

- (void) dealloc {
    pthread_mutex_lock(&_lock);
    _invalidated = YES;
    _presentDelegate = nil;
    _surface.present = NULL;
    _surface.ctx = NULL;
    while (_inFlightPresents > 0)
        pthread_cond_wait(&_drainCond, &_lock);
    pthread_mutex_unlock(&_lock);
    pthread_cond_destroy(&_drainCond);
    pthread_mutex_destroy(&_lock);
    [super dealloc];
}

- (void) setPresentDelegate: (id<CGSSurfaceMacOSPresentDelegate>) delegate {
    pthread_mutex_lock(&_lock);
    _presentDelegate = delegate;
    if (delegate == nil) {
        while (_inFlightPresents > 0)
            pthread_cond_wait(&_drainCond, &_lock);
    }
    pthread_mutex_unlock(&_lock);
}

- (void) setOpaque: (BOOL) opaque {
    pthread_mutex_lock(&_lock);
    _surface.opaque = opaque ? 1u : 0u;
    pthread_mutex_unlock(&_lock);
}

- (void) updateBackingScalePct: (uint32_t) scalePct {
    uint32_t clamped = clampScalePct(scalePct);
    pthread_mutex_lock(&_lock);
    uint32_t newW = scaledPixels(_framePt.size.width, clamped);
    uint32_t newH = scaledPixels(_framePt.size.height, clamped);
    if (clamped != _surface.scale_pct || newW != _surface.width_px || newH != _surface.height_px) {
        _surface.scale_pct = clamped;
        _surface.width_px = newW;
        _surface.height_px = newH;
        __atomic_add_fetch(&_surface.generation, 1u, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&_lock);
}

- (void) updateWindowSize: (CGSize) windowSizePt {
    if (!isfinite(windowSizePt.width) || !isfinite(windowSizePt.height))
        return;
    pthread_mutex_lock(&_lock);
    _windowSizePt = windowSizePt;
    pthread_mutex_unlock(&_lock);
}

- (BOOL) hasPresented {
    BOOL presented;
    pthread_mutex_lock(&_lock);
    presented = _hasPresented;
    pthread_mutex_unlock(&_lock);
    return presented;
}

- (CGError) setBounds: (CGRect) rect {
    if (!validRect(rect))
        return kCGErrorIllegalArgument;
    pthread_mutex_lock(&_lock);
    if (_invalidated) {
        pthread_mutex_unlock(&_lock);
        return kCGErrorFailure;
    }
    _framePt = rect;
    uint32_t newW = scaledPixels(rect.size.width, _surface.scale_pct);
    uint32_t newH = scaledPixels(rect.size.height, _surface.scale_pct);
    if (newW != _surface.width_px || newH != _surface.height_px) {
        _surface.width_px = newW;
        _surface.height_px = newH;
        __atomic_add_fetch(&_surface.generation, 1u, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&_lock);
    [self _boundsDidChange: rect];
    return kCGSErrorSuccess;
}

- (CGError) setVisible: (BOOL) visible {
    pthread_mutex_lock(&_lock);
    if (_invalidated) {
        pthread_mutex_unlock(&_lock);
        return kCGErrorFailure;
    }
    _surface.visible = visible ? 1u : 0u;
    pthread_mutex_unlock(&_lock);
    return kCGSErrorSuccess;
}

- (void *) nativeWindow {
    return &_surface;
}

- (void) invalidate {
    pthread_mutex_lock(&_lock);
    BOOL wasInvalidated = _invalidated;
    _invalidated = YES;
    _presentDelegate = nil;
    _surface.visible = 0u;
    _surface.present = NULL;
    _surface.ctx = NULL;
    while (_inFlightPresents > 0)
        pthread_cond_wait(&_drainCond, &_lock);
    pthread_mutex_unlock(&_lock);
    if (!wasInvalidated)
        [super invalidate];
}

- (int) presentBytes: (const void *) bytes
               width: (uint32_t) width
              height: (uint32_t) height
         bytesPerRow: (uint32_t) bytesPerRow
              opaque: (uint32_t) opaque {
    if (bytes == NULL || width == 0u || height == 0u ||
        width > UINT32_MAX / 4u || bytesPerRow < width * 4u ||
        (bytesPerRow % 4u) != 0u || height > UINT32_MAX / bytesPerRow)
        return 0;

    CGSWindowMacOS *win = nil;
    id<CGSSurfaceMacOSPresentDelegate> delegate = nil;
    uint32_t scalePct;
    CGSize logicalSize;
    BOOL fullWindow;

    pthread_mutex_lock(&_lock);
    if (_invalidated || _window == nil || !_surface.visible) {
        pthread_mutex_unlock(&_lock);
        return 0;
    }
    _inFlightPresents++;
    win = (CGSWindowMacOS *) [_window retain];
    delegate = [_presentDelegate retain];
    scalePct = _surface.scale_pct;
    logicalSize = _framePt.size;
    fullWindow = rectCoversWindow(_framePt, _windowSizePt);
    pthread_mutex_unlock(&_lock);

    BOOL presented = NO;
    if (delegate != nil && !fullWindow) {
        presented = [delegate surfaceDidPresentBytes: bytes
                                               width: width
                                              height: height
                                         bytesPerRow: bytesPerRow
                                              opaque: opaque != 0u];
    } else {
        NSData *copy = [[NSData alloc] initWithBytes: bytes length: (size_t) height * bytesPerRow];
        if (copy != nil) {
            uint32_t scale120 = (uint32_t) llround((double) scalePct * 1.2);
            int32_t intScale = (int32_t) ceil((double) scalePct / 100.0);
            [win setPresentedBackingScale: scale120 integerScale: intScale logicalSize: logicalSize];
            presented = [win presentBackingBytes: [copy bytes]
                                           width: width
                                          height: height
                                     bytesPerRow: bytesPerRow
                                          damage: CGRectMake(0.0, 0.0, (CGFloat) width, (CGFloat) height)
                                          opaque: opaque != 0u
                                           owner: copy];
            [copy release];
        }
    }

    pthread_mutex_lock(&_lock);
    if (presented)
        _hasPresented = YES;
    _inFlightPresents--;
    if (_inFlightPresents == 0)
        pthread_cond_broadcast(&_drainCond);
    pthread_mutex_unlock(&_lock);
    [delegate release];
    [win release];
    return presented ? 1 : 0;
}

@end
