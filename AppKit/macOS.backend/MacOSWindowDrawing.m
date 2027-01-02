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

#import "MacOSWindow.h"

#import <AppKit/NSWindow.h>
#import <Onyx2D/O2ColorSpace.h>
#import <Onyx2D/O2Context_builtin_FT.h>
#import <Onyx2D/O2Surface.h>
#include <math.h>
#include <string.h>

// The context draws in points: its transform scales them to the pixels of the backing (the backing is the window's size
// rounded up to whole pixels, so the scale is that of each axis), with the y axis flipped, as the backing has its top row
// first.
@interface MacOSDrawingContext : O2Context_builtin_FT
- (id) initWithSurface: (O2Surface *) surface points: (CGSize) points;
@end

@implementation MacOSDrawingContext
- (id) initWithSurface: (O2Surface *) surface points: (CGSize) points {
    if ((self = [super initWithSurface: surface flipped: NO]) != nil) {
        mab_transform t = mab_user_to_device((uint32_t) O2SurfaceGetWidth(surface), (uint32_t) O2SurfaceGetHeight(surface),
                                             points.width, points.height);
        _userToDeviceTransform = O2AffineTransformMake(t.a, t.b, t.c, t.d, t.tx, t.ty);
        O2ContextSetCTM(self, O2AffineTransformIdentity);
    }
    return self;
}
@end

@implementation MacOSWindow (Drawing)

- (O2Context *) cgContext {
    @synchronized(self) {
        if (_invalidated)
            return nil;
        // What is drawn through the context is not known: the next flush gives the host all of it.
        if (_context != nil) {
            mab_damage_mark_full(&_damage);
            return [[_context retain] autorelease];
        }
        uint32_t scalePct = mab_scale_pct([_cgsWindow toplevelBackingScaleFactor]);
        uint32_t width, height;
        if (!mab_backing_extent(_frame.size.width, _frame.size.height, scalePct, &width, &height)) {
            if (!_loggedBackingSize) {
                _loggedBackingSize = YES;
                NSLog(@"macOS.backend: a window of %g x %g points at %u percent has no backing the host can show",
                      _frame.size.width, _frame.size.height, scalePct);
            }
            return nil;
        }
        O2ColorSpaceRef colorSpace = O2ColorSpaceCreateDeviceRGB();
        // BGRA bytes in memory on all guest architectures, matching CGSWindow and DH_PIX_BGRA_LE.
        O2Surface *surface = [[O2Surface alloc] initWithBytes: NULL
                                                        width: width
                                                       height: height
                                             bitsPerComponent: 8
                                                  bytesPerRow: 0
                                                   colorSpace: colorSpace
                                                   bitmapInfo: kO2ImageAlphaPremultipliedFirst | kO2BitmapByteOrder32Little];
        O2ColorSpaceRelease(colorSpace);
        _context = [[MacOSDrawingContext alloc] initWithSurface: surface points: _frame.size];
        [surface release];
        if (_context == nil)
            return nil;
        _contextScalePct = scalePct;
        _contextPoints = _frame.size;
        _generation++;
        mab_damage_reset(&_damage);
        return [[_context retain] autorelease];
    }
}

// The backing is replaced (a new size or scale): the host is to forget the old one, and the NSWindow its contexts.
- (void) dropBacking {
    CGSWindow *cgsWindow;
    @synchronized(self) {
        [_context release];
        _context = nil;
        _generation++;
        mab_damage_reset(&_damage);
        cgsWindow = [_cgsWindow retain];
    }
    [cgsWindow discardPresentedBacking];
    [cgsWindow release];
    [_delegate platformWindowDidInvalidateCGContext: self];
}

- (void) dirtyRect: (CGRect) rect {
    @synchronized(self) {
        if (_context == nil)
            return;
        O2Surface *surface = [_context surface];
        mab_damage_add(&_damage, (mab_rect){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height},
                       _contextPoints.width, _contextPoints.height, (uint32_t) O2SurfaceGetWidth(surface),
                       (uint32_t) O2SurfaceGetHeight(surface));
    }
}

// The only call that gives the host pixels. It can come from any thread, and the present can wait for the host (2 s), so
// no lock is held across it: the state is read and cleared under the lock, the call is made outside it, and what became
// of the backing meanwhile is looked at afterwards (a new backing has a new generation).
- (void) flushBuffer {
    // The NSWindow can let go of this window while a present waits for the host.
    [self retain];
    [self flushBufferRetained];
    [self release];
}

- (void) flushBufferRetained {
    CGSWindow *cgsWindow;
    O2Context *context;
    uint32_t scalePct;
    uint64_t generation;
    CGRect damage;
    CGSize points;
    const void *pixels;
    size_t width, height, stride;
    @synchronized(self) {
        if (_context == nil || _invalidated || _cgsWindow == nil)
            return;
        O2ContextFlush(_context);
        if (!mab_damage_pending(&_damage))
            return;
        O2Surface *surface = [_context surface];
        pixels = O2SurfaceGetPixelBytes(surface);
        width = O2SurfaceGetWidth(surface);
        height = O2SurfaceGetHeight(surface);
        stride = O2SurfaceGetBytesPerRow(surface);
        if (pixels == NULL || width == 0 || height == 0 || stride < width * 4)
            return;
        mab_rect part = mab_damage_take(&_damage, (uint32_t) width, (uint32_t) height);
        damage = CGRectMake(part.x, part.y, part.w, part.h);
        scalePct = _contextScalePct;
        points = _contextPoints;
        generation = _generation;
        cgsWindow = [_cgsWindow retain];
        context = [_context retain];
    }
    [cgsWindow setPresentedBackingScale: mab_scale120(scalePct)
                           integerScale: (int32_t) ceil(scalePct / 100.0)
                            logicalSize: points];
    BOOL presented = [cgsWindow presentBackingBytes: pixels
                                              width: width
                                             height: height
                                        bytesPerRow: stride
                                             damage: damage
                                             opaque: !_translucent
                                              owner: context];
    BOOL again = NO;
    @synchronized(self) {
        // A failed present, or one of a backing that was replaced meanwhile, leaves the whole current backing to be presented.
        mab_present_verdict verdict = mab_present_result(generation, _generation, presented);
        if (verdict != MAB_PRESENT_DONE)
            mab_damage_mark_full(&_damage);
        again = verdict == MAB_PRESENT_REDO && _context != nil;
    }
    [context release];
    [cgsWindow release];
    if (again)
        [self performSelectorOnMainThread: @selector(flushThroughWindow)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) flushThroughWindow {
    if ([_delegate respondsToSelector: @selector(flushWindow)])
        [(id) _delegate flushWindow];
    else
        [self flushBuffer];
}

- (BOOL) compositeBGRABytes: (const void *) bytes
                      width: (uint32_t) width
                     height: (uint32_t) height
                bytesPerRow: (uint32_t) bytesPerRow
                  cocoaRect: (CGRect) cocoaRect
                     opaque: (BOOL) opaque {
    if (bytes == NULL || width == 0u || height == 0u ||
        width > UINT32_MAX / 4u || bytesPerRow < width * 4u ||
        (bytesPerRow % 4u) != 0u || height > UINT32_MAX / bytesPerRow ||
        !isfinite(cocoaRect.origin.x) || !isfinite(cocoaRect.origin.y) ||
        !isfinite(cocoaRect.size.width) || !isfinite(cocoaRect.size.height) ||
        cocoaRect.size.width < 0.0 || cocoaRect.size.height < 0.0)
        return NO;
    O2Context *context = nil;
    @synchronized(self) {
        if (_invalidated)
            return NO;
        context = [_context retain];
    }
    if (context == nil) {
        context = [[self cgContext] retain];
        if (context == nil)
            return NO;
    }
    @synchronized(self) {
        if (_invalidated || context != _context) {
            [context release];
            return NO;
        }
        O2Surface *surface = [context surface];
        uint8_t *dstBase = (uint8_t *) O2SurfaceGetPixelBytes(surface);
        size_t dstW = O2SurfaceGetWidth(surface);
        size_t dstH = O2SurfaceGetHeight(surface);
        size_t dstStride = O2SurfaceGetBytesPerRow(surface);
        if (dstBase == NULL || dstW == 0 || dstH == 0 || dstStride < dstW * 4) {
            [context release];
            return NO;
        }
        double scaleX = _contextPoints.width > 0.0 ? (double) dstW / _contextPoints.width : 1.0;
        double scaleY = _contextPoints.height > 0.0 ? (double) dstH / _contextPoints.height : 1.0;
        int64_t dstX = (int64_t) llround(cocoaRect.origin.x * scaleX);
        int64_t dstY = (int64_t) llround((_contextPoints.height - CGRectGetMaxY(cocoaRect)) * scaleY);
        int64_t x0 = dstX < 0 ? 0 : dstX;
        int64_t y0 = dstY < 0 ? 0 : dstY;
        int64_t x1 = dstX + (int64_t) width > (int64_t) dstW ? (int64_t) dstW : dstX + (int64_t) width;
        int64_t y1 = dstY + (int64_t) height > (int64_t) dstH ? (int64_t) dstH : dstY + (int64_t) height;
        if (x1 <= x0 || y1 <= y0) {
            [context release];
            return NO;
        }
        const uint8_t *srcBase = (const uint8_t *) bytes;
        for (int64_t y = y0; y < y1; y++) {
            const uint8_t *sr = srcBase + (size_t) (y - dstY) * bytesPerRow + (size_t) (x0 - dstX) * 4u;
            uint8_t *dr = dstBase + (size_t) y * dstStride + (size_t) x0 * 4u;
            int64_t count = x1 - x0;
            if (opaque) {
                memcpy(dr, sr, (size_t) count * 4u);
                for (int64_t x = 0; x < count; x++)
                    dr[x * 4 + 3] = 0xFFu;
            } else {
                for (int64_t x = 0; x < count; x++) {
                    unsigned a = sr[x * 4 + 3];
                    unsigned inv = 255u - a;
                    for (int c = 0; c < 4; c++) {
                        unsigned v = (unsigned) sr[x * 4 + c] + (((unsigned) dr[x * 4 + c] * inv + 127u) / 255u);
                        dr[x * 4 + c] = (uint8_t) (v > 255u ? 255u : v);
                    }
                }
            }
        }
        mab_damage_add(&_damage, (mab_rect){cocoaRect.origin.x, cocoaRect.origin.y, cocoaRect.size.width, cocoaRect.size.height},
                       _contextPoints.width, _contextPoints.height, (uint32_t) dstW, (uint32_t) dstH);
    }
    [context release];
    [self flushBuffer];
    return YES;
}

@end
