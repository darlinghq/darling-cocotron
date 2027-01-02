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

#ifndef CGSSURFACEMACOS_H
#define CGSSURFACEMACOS_H

#import <CoreGraphics/CGSMacOSSurface.h>
#import <CoreGraphics/CGSSurface.h>
#include <pthread.h>

@protocol CGSSurfaceMacOSPresentDelegate <NSObject>
- (BOOL) surfaceDidPresentBytes: (const void *) bytes
                          width: (uint32_t) width
                         height: (uint32_t) height
                    bytesPerRow: (uint32_t) bytesPerRow
                         opaque: (BOOL) opaque;
@end

@interface CGSSurfaceMacOS : CGSSurface {
    pthread_mutex_t _lock;
    pthread_cond_t _drainCond;
    unsigned _inFlightPresents;
    cgs_macos_surface _surface;
    CGRect _framePt; // in parent window points, top-left origin
    CGSize _windowSizePt;
    BOOL _invalidated;
    BOOL _hasPresented;
    id<CGSSurfaceMacOSPresentDelegate> _presentDelegate; // not retained: owner clears on dealloc
}

- (void) setPresentDelegate: (id<CGSSurfaceMacOSPresentDelegate>) delegate;
- (void) setOpaque: (BOOL) opaque;
- (void) updateBackingScalePct: (uint32_t) scalePct;
- (void) updateWindowSize: (CGSize) windowSizePt;
- (BOOL) hasPresented;

@end

#endif
