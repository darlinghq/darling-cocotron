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

#import "MacOSSubWindow.h"
#import "MacOSWindow.h"
#import <CoreGraphics/CGSSurface.h>
#import <CoreGraphics/CGSWindow.h>
#include <math.h>

@interface CGSSurface (MacOSSubWindowSurface)
- (void) setPresentDelegate: (id) delegate;
- (void) setOpaque: (BOOL) opaque;
- (BOOL) hasPresented;
@end

static CGRect topLeftBoundsFromCocoa(CGRect cocoaFrame, CGSize parentSize) {
    CGFloat w = cocoaFrame.size.width >= 1.0 ? cocoaFrame.size.width : 1.0;
    CGFloat h = cocoaFrame.size.height >= 1.0 ? cocoaFrame.size.height : 1.0;
    CGFloat y = parentSize.height - CGRectGetMaxY(cocoaFrame);
    return CGRectMake(cocoaFrame.origin.x, y, w, h);
}

static BOOL validSubFrame(CGRect frame) {
    return isfinite(frame.origin.x) && isfinite(frame.origin.y) &&
           isfinite(frame.size.width) && isfinite(frame.size.height) &&
           frame.size.width >= 0.0 && frame.size.height >= 0.0;
}

@implementation MacOSSubWindow

- (id) initWithParentWindow: (MacOSWindow *) parent frame: (CGRect) frame {
    if ((self = [super init]) == nil)
        return nil;
    CGSWindow *cgsWindow = [parent cgsWindow];
    if (cgsWindow == nil || !validSubFrame(frame)) {
        [self release];
        return nil;
    }
    _parent = [parent retain];
    _frame = frame;
    _visible = YES;
    _opaque = YES;
    _surface = [[cgsWindow createSurface] retain];
    if (_surface == nil) {
        [_parent release];
        _parent = nil;
        [self release];
        return nil;
    }
    if ([_surface respondsToSelector: @selector(setPresentDelegate:)])
        [_surface setPresentDelegate: self];
    if ([_surface respondsToSelector: @selector(setOpaque:)])
        [_surface setOpaque: _opaque];
    [_surface setBounds: topLeftBoundsFromCocoa(frame, [_parent frameSize])];
    [_surface setVisible: _visible];
    return self;
}

- (void) dealloc {
    if ([_surface respondsToSelector: @selector(setPresentDelegate:)])
        [_surface setPresentDelegate: nil];
    [_surface invalidate];
    [_surface release];
    [_parent release];
    [super dealloc];
}

- (void *) nativeWindow {
    return [_surface nativeWindow];
}

- (CGFloat) backingScaleFactor {
    CGSWindow *win = [_parent cgsWindow];
    return win != nil ? [win toplevelBackingScaleFactor] : 1.0;
}

- (CGSize) drawablePixelSize {
    cgs_macos_surface *s = (cgs_macos_surface *) [_surface nativeWindow];
    if (s == NULL || s->magic != CGS_MACOS_SURFACE_MAGIC)
        return CGSizeZero;
    return CGSizeMake((CGFloat) s->width_px, (CGFloat) s->height_px);
}

- (void) setFrame: (CGRect) frame {
    if (!validSubFrame(frame))
        return;
    @synchronized(self) {
        _frame = frame;
    }
    [_surface setBounds: topLeftBoundsFromCocoa(frame, [_parent frameSize])];
}

- (void) setOpaque: (BOOL) opaque {
    _opaque = opaque;
    if ([_surface respondsToSelector: @selector(setOpaque:)])
        [_surface setOpaque: opaque];
}

- (void) showAtFirstPresent {
    if (![_surface respondsToSelector: @selector(hasPresented)] || ![_surface hasPresented]) {
        _waitingFirstPresent = YES;
        [_surface setVisible: NO];
    }
}

- (void) willPresent {
    if (_waitingFirstPresent) {
        _waitingFirstPresent = NO;
        [_surface setVisible: _visible];
    }
}

- (void) show {
    _visible = YES;
    if (!_waitingFirstPresent)
        [_surface setVisible: YES];
}

- (void) hide {
    _visible = NO;
    [_surface setVisible: NO];
}

- (void) flush {
    // Presentation runs synchronously inside cgs_macos_surface.present before kCGLWindowDidSwapNotification.
}

- (BOOL) requiresMainThreadPresentation {
    return NO;
}

- (BOOL) surfaceDidPresentBytes: (const void *) bytes
                          width: (uint32_t) width
                         height: (uint32_t) height
                    bytesPerRow: (uint32_t) bytesPerRow
                         opaque: (BOOL) opaque {
    CGRect frame;
    @synchronized(self) {
        frame = _frame;
    }
    return [_parent compositeBGRABytes: bytes
                                 width: width
                                height: height
                           bytesPerRow: bytesPerRow
                             cocoaRect: frame
                                opaque: opaque];
}

@end
