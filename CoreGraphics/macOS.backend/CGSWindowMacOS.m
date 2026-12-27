/* CoreGraphics macOS backend: a window of the host.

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

#import "CGSWindowMacOS.h"

#import <CoreGraphics/CGSWindow.h>

#import "CGSSurfaceMacOS.h"

// The pixel layout the host is told the backing has.
#if __BIG_ENDIAN__
#define PIXEL_ORDER DH_PIX_ARGB_BE
#else
#define PIXEL_ORDER DH_PIX_BGRA_LE
#endif

// The title the host accepts at most.
#define TITLE_MAX_BYTES 512

@interface CGSWindowMacOS ()
- (CGError) applyFrame: (CGRect) frame;
- (void) invalidateHost;
- (BOOL) finishPresent: (const cgs_present_outcome *) outcome;
- (void) cancelRetryTimerOnMain;
- (void) hostWindowGone;
- (void) releaseHeldButtons;
- (void) hostEvent: (const dh_event *) event;
- (void) retryFired;
- (void) armRetryTimer: (NSNumber *) milliseconds;
- (void) cancelRetryTimer;
@end

static uint32_t sLoggedWindowEventTypes;

static void retryTimerFired(CFRunLoopTimerRef timer, void *info) {
    [(CGSWindowMacOS *) info retryFired];
}

static int windowEvent(const dh_event *event, void *context) {
    [(CGSWindowMacOS *) context hostEvent: event];
    return 0;
}


@implementation CGSWindowMacOS

- (CGSConnectionMacOS *) macConnection {
    return (CGSConnectionMacOS *) _connection;
}

- (instancetype) initToplevelWithAttributes: (const CGSToplevelAttributes *) attributes
                                 connection: (CGSConnectionMacOS *) connection
                                   windowID: (CGSWindowID) windowID {
    self = [super initWithRegion: NULL connection: connection windowID: windowID];
    if (self == nil)
        return nil;

    uint32_t scale;
    double mainMaxY;
    if (![connection getMainScalePct: &scale maxY: &mainMaxY]) {
        NSLog(@"macOS.backend: the host has no screen to put a window on");
        [self release];
        return nil;
    }
    _frame = attributes->frame;
    cgs_rect points = {_frame.origin.x, _frame.origin.y, _frame.size.width, _frame.size.height};
    dh_window_desc desc;
    cgs_frame_to_host(points, mainMaxY, scale, &desc);
    // CREATE takes x = y = 0; the position is set by FRAME. The region is reserved at the largest size the window
    // can have at any scale.
    uint32_t maxW = cgs_max_dim(points.w, desc.w), maxH = cgs_max_dim(points.h, desc.h);
    if (maxW == 0 || maxH == 0) {
        NSLog(@"macOS.backend: a window of %u x %u pixels is larger than the host's limit of %u", desc.w, desc.h,
              (unsigned) DH_WINDOW_MAX_DIM);
        [self release];
        return nil;
    }
    dh_window_desc create = {0, 0, desc.w, desc.h, maxW, maxH, DH_STYLE_BORDERLESS, scale, PIXEL_ORDER,
                             DH_ALPHA_OPAQUE_X};
    int32_t status;
    _hwin = cgs_hwin_create(connection->_host, &create, &status);
    if (_hwin == NULL) {
        [connection noteStatus: status call: "dh_window_create"];
        [self release];
        return nil;
    }
    _scalePct = _presentScalePct = scale;
    _ev.frame = points;
    _ev.main_max_y = mainMaxY;
    _ev.scale_pct = scale;
    _ev.max_w = maxW;
    _ev.max_h = maxH;
    _doorbell = [connection newDoorbellForChannel: _hwin->handle];
    if ([self applyFrame: _frame] != kCGSErrorSuccess) {
        [self invalidateHost];
        [self release];
        return nil;
    }
    return self;
}

// What the host holds of this window goes: the source before the window (it belongs to the window's queue).
- (void) invalidateHost {
    [self cancelRetryTimer];
    [[self macConnection] removeDoorbell: _doorbell];
    _doorbell = NULL;
    if (_hwin != NULL)
        cgs_hwin_destroy(_hwin);
}

- (void) invalidate {
    if (!_invalidated) {
        _invalidated = YES;
        [self invalidateHost];
        [[self macConnection] orderWindowID: _windowId mode: kCGSOrderOut relativeTo: 0];
    }
    [super invalidate];
}

- (void) dealloc {
    if (!_invalidated)
        [self invalidateHost];
    if (_hwin != NULL)
        cgs_hwin_free(_hwin);
    [_title release];
    [super dealloc];
}

#pragma mark - Frame, order, title

// The frame in Cocoa global points (bottom left of the main display, y up). The size is clamped to what the window was
// made for; the frame that holds is reported to the UI layer.
- (CGError) applyFrame: (CGRect) frame {
    if (_invalidated || _hwin == NULL)
        return kCGErrorIllegalArgument;
    cgs_rect points = {frame.origin.x, frame.origin.y, MAX(frame.size.width, 1), MAX(frame.size.height, 1)};
    dh_window_desc desc;
    cgs_frame_to_host(points, _ev.main_max_y, _scalePct, &desc);
    BOOL clamped = NO;
    if (desc.w > _hwin->max_w) {
        desc.w = _hwin->max_w;
        points.w = desc.w * 100.0 / _scalePct;
        clamped = YES;
    }
    if (desc.h > _hwin->max_h) {
        desc.h = _hwin->max_h;
        points.h = desc.h * 100.0 / _scalePct;
        clamped = YES;
    }
    // The origin is that of the frame asked for, the top edge of the clamped one stays where the UI layer put it.
    points.y = frame.origin.y + frame.size.height - points.h;
    cgs_frame_to_host(points, _ev.main_max_y, _scalePct, &desc);
    desc.w = MIN(desc.w, _hwin->max_w);
    desc.h = MIN(desc.h, _hwin->max_h);
    int32_t status = cgs_hwin_set(_hwin, DH_WSET_FRAME, &desc, NULL, 0);
    if (status != DH_OK) {
        // The frame that was stored stays, so what the UI layer believes is what the window had.
        [[self macConnection] noteStatus: status call: "dh_window_set(FRAME)"];
        return kCGErrorIllegalArgument;
    }
    _frame = CGRectMake(points.x, points.y, points.w, points.h);
    _ev.frame = points;
    if (clamped) {
        NSLog(@"macOS.backend: window %u cannot be larger than %u x %u pixels, it was made that size", _windowId,
              _hwin->max_w, _hwin->max_h);
        CGSToplevelEvent event = {.kind = kCGSToplevelEventFrameChanged, .rect = _frame, .resized = true};
        [self postToplevelEvent: &event];
    }
    return kCGSErrorSuccess;
}

- (CGError) setToplevelFrame: (CGRect) frame {
    return [self applyFrame: frame];
}

- (CGError) moveTo: (const CGPoint *) point {
    // CG global, top left; the frame is kept in Cocoa global.
    CGRect frame = _frame;
    frame.origin = CGPointMake(point->x, _ev.main_max_y - point->y - frame.size.height);
    return [self applyFrame: frame];
}

- (CGError) getRect: (CGRect *) outRect {
    if (outRect == NULL)
        return kCGErrorIllegalArgument;
    *outRect = CGRectMake(_frame.origin.x, _ev.main_max_y - _frame.origin.y - _frame.size.height, _frame.size.width,
                          _frame.size.height);
    return kCGSErrorSuccess;
}

- (CGFloat) toplevelBackingScaleFactor {
    return _scalePct / 100.0;
}

- (void) mainGeometryChanged {
    uint32_t scale;
    double maxY;
    if ([[self macConnection] getMainScalePct: &scale maxY: &maxY])
        _ev.main_max_y = maxY;
}

- (CGError) orderWindow: (CGSWindowOrderingMode) place relativeTo: (CGSWindow *) window {
    if (_invalidated || _hwin == NULL)
        return kCGErrorIllegalArgument;
    CGSConnectionMacOS *connection = [self macConnection];
    [connection orderWindowID: _windowId mode: place relativeTo: window != nil ? window.windowId : 0];
    if (place == kCGSOrderOut) {
        [self cancelRetryTimer];
        cgs_hwin_retry_cancel(_hwin);
    }
    int32_t status = cgs_hwin_set(_hwin, place == kCGSOrderOut ? DH_WSET_HIDE : DH_WSET_SHOW, NULL, NULL, 0);
    [connection noteStatus: status call: place == kCGSOrderOut ? "dh_window_set(HIDE)" : "dh_window_set(SHOW)"];
    // The provider no longer has the window. A hide of it asks for nothing: it is hidden from the UI layer's side.
    if (status == DH_E_HANDLE && place != kCGSOrderOut)
        [self hostWindowGone];
    return kCGSErrorSuccess;
}

- (CGError) setProperty: (CFStringRef) key value: (CFTypeRef) value {
    if (key == NULL || CFStringCompare(key, kCGSWindowTitle, 0) != kCFCompareEqualTo)
        return kCGErrorIllegalArgument;
    NSString *title = (NSString *) value;
    if (value != NULL && ![title isKindOfClass: [NSString class]])
        return kCGErrorTypeCheck;
    [_title release];
    _title = [title copy];
    const char *utf8 = _title != nil ? [_title UTF8String] : "";
    uint32_t bytes = cgs_utf8_cut(utf8, (uint32_t) strlen(utf8), TITLE_MAX_BYTES);
    int32_t status = _hwin != NULL && !_invalidated ? cgs_hwin_set(_hwin, DH_WSET_TITLE, NULL, utf8, bytes) : DH_OK;
    if (status != DH_OK)
        [[self macConnection] noteStatus: status call: "dh_window_set(TITLE)"];
    return kCGSErrorSuccess;
}

- (CGError) getProperty: (CFStringRef) key value: (CFTypeRef *) value {
    if (value == NULL || key == NULL || CFStringCompare(key, kCGSWindowTitle, 0) != kCFCompareEqualTo)
        return kCGErrorIllegalArgument;
    *value = _title != nil ? CFRetain((CFTypeRef) _title) : NULL;
    return kCGSErrorSuccess;
}

- (void *) nativeWindow {
    return NULL;
}

- (CGError) setRegion: (CGSRegionRef) region {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: window shapes are not supported"];
    return kCGErrorNotImplemented;
}

- (CGSSurface *) createSurface {
    [NSException raise: NSInvalidArgumentException format: @"macOS.backend: surfaces are not supported at G3"];
    return nil;
}

- (void) presentRect: (CGRect) rect {
    [NSException raise: NSInvalidArgumentException
                format: @"macOS.backend: presentRect: is not supported, present through presentBackingBytes:"];
}

@end
