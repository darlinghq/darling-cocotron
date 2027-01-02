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

#import "CGSMacOSOrder.h"
#import "CGSSurfaceMacOS.h"

// CGSWindow, CGDirectDisplay, and AppKit/macOS.backend all produce BGRA8 bytes on every guest architecture.
#define PIXEL_ORDER DH_PIX_BGRA_LE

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
- (void) postAction: (const cgs_action *) action;
- (void) releaseHeldKeys;
@end

static uint32_t sLoggedWindowEventTypes;

static void retryTimerFired(CFRunLoopTimerRef timer, void *info) {
    [(CGSWindowMacOS *) info retryFired];
}

static int windowEvent(const dh_event *event, void *context) {
    [(CGSWindowMacOS *) context hostEvent: event];
    return 0;
}


// The host's style for bits of NSWindowStyleMask.
static uint32_t hostStyle(unsigned int mask) {
    if (!(mask & 1u))
        return DH_STYLE_BORDERLESS;
    return DH_STYLE_TITLED | (mask & 2u ? DH_STYLE_CLOSABLE : 0) | (mask & 4u ? DH_STYLE_MINIATURIZABLE : 0) |
           (mask & 8u ? DH_STYLE_RESIZABLE : 0);
}

static uint32_t hostStyleFromCGS(uint32_t flags) {
    if (flags & kCGSWindowStyleUnmanaged)
        return DH_STYLE_BORDERLESS | DH_STYLE_POPUP;
    if (flags & kCGSWindowStyleBorderless)
        return DH_STYLE_BORDERLESS;
    uint32_t s = DH_STYLE_TITLED;
    if (!(flags & kCGSWindowStyleNoClose))
        s |= DH_STYLE_CLOSABLE;
    if (!(flags & kCGSWindowStyleFixedSize))
        s |= DH_STYLE_RESIZABLE;
    return s;
}

@implementation CGSWindowMacOS

- (CGSConnectionMacOS *) macConnection {
    return (CGSConnectionMacOS *) _connection;
}

// A window of the host with the doorbell of its queue, or NULL with the reason in the log and nothing left behind.
- (cgs_hwin *) makeHostWindowWidth: (uint32_t) width
                            height: (uint32_t) height
                              maxW: (uint32_t) maxW
                              maxH: (uint32_t) maxH
                          doorbell: (CGSMacOSDoorbell **) doorbell {
    CGSConnectionMacOS *connection = [self macConnection];
    // CREATE takes x = y = 0; the position is set by FRAME.
    dh_window_desc create = {0, 0, width, height, maxW, maxH, _hostStyle, _scalePct, PIXEL_ORDER,
                             _hostAlpha};
    int32_t status;
    cgs_hwin *hwin = cgs_hwin_create(connection->_host, &create, &status);
    if (hwin == NULL) {
        [connection noteStatus: status call: "dh_window_create"];
        return NULL;
    }
    // The doorbell is asked for after the window, and a window that cannot have one is not made.
    if (![connection newDoorbellForChannel: hwin->handle doorbell: doorbell]) {
        cgs_hwin_destroy(hwin);
        cgs_hwin_free(hwin);
        [connection handleLoss];
        return NULL;
    }
    return hwin;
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
    _hostStyle = attributes->unmanaged ? DH_STYLE_BORDERLESS | DH_STYLE_POPUP : hostStyle(attributes->frameStyle);
    _hostAlpha = attributes->translucent ? DH_ALPHA_PREMUL : DH_ALPHA_OPAQUE_X;
    _scalePct = _presentScalePct = scale;
    cgs_rect points = {_frame.origin.x, _frame.origin.y, _frame.size.width, _frame.size.height};
    dh_window_desc desc;
    cgs_frame_to_host(points, mainMaxY, scale, &desc);
    // The region is reserved at the largest size the window can have at any scale.
    uint32_t maxW = cgs_max_dim(points.w, desc.w), maxH = cgs_max_dim(points.h, desc.h);
    if (maxW == 0 || maxH == 0) {
        NSLog(@"macOS.backend: a window of %u x %u pixels is larger than the host's limit of %u", desc.w, desc.h,
              (unsigned) DH_WINDOW_MAX_DIM);
        [self release];
        return nil;
    }
    // A window the user can resize may become as large as the main display.
    if (_hostStyle & DH_STYLE_RESIZABLE) {
        CGSize display = CGDisplayBounds(CGMainDisplayID()).size;
        maxW = MIN(MAX(maxW, (uint32_t) ceil(display.width * scale / 100.0)), DH_WINDOW_MAX_DIM);
        maxH = MIN(MAX(maxH, (uint32_t) ceil(display.height * scale / 100.0)), DH_WINDOW_MAX_DIM);
    }
    _hwin = [self makeHostWindowWidth: desc.w height: desc.h maxW: maxW maxH: maxH doorbell: &_doorbell];
    if (_hwin == NULL) {
        [self release];
        return nil;
    }
    _ev.frame = points;
    _ev.main_max_y = mainMaxY;
    _ev.scale_pct = scale;
    _ev.max_w = maxW;
    _ev.max_h = maxH;
    if ([self applyFrame: _frame] != kCGSErrorSuccess) {
        [self invalidateHost];
        [self release];
        return nil;
    }
    return self;
}

- (instancetype) initWithRegion: (CGSRegionRef) region
                     connection: (CGSConnectionMacOS *) connection
                       windowID: (CGSWindowID) windowID {
    CGRect rect = CGRectMake(0, 0, 1, 1);
    if (region != NULL)
        CGSRegionToRect(region, &rect);
    if (!(rect.size.width >= 1) || !(rect.size.height >= 1)) {
        [self release];
        return nil;
    }
    uint32_t scale;
    double mainMaxY;
    if (![connection getMainScalePct: &scale maxY: &mainMaxY]) {
        [self release];
        return nil;
    }
    CGSToplevelAttributes attrs;
    memset(&attrs, 0, sizeof attrs);
    attrs.frame = CGRectMake(rect.origin.x, mainMaxY - rect.origin.y - rect.size.height,
                             rect.size.width, rect.size.height);
    attrs.frameStyle = 1u | 2u | 8u;
    self = [self initToplevelWithAttributes: &attrs connection: connection windowID: windowID];
    if (self != nil)
        _carbonWindow = YES;
    return self;
}

// What the host holds of this window goes: the doorbell source before the window (it belongs to the window's queue).
- (void) invalidateHost {
    [self cancelRetryTimer];
    NSArray *surfaces = nil;
    @synchronized(_surfaces) {
        surfaces = [[_surfaces allValues] copy];
    }
    for (CGSSurface *surface in surfaces)
        [surface invalidate];
    [surfaces release];
    CGSConnectionMacOS *connection = [self macConnection];
    [connection removeDoorbell: _doorbell];
    _doorbell = NULL;
    if (_hwin != NULL) {
        cgs_hwin_destroy(_hwin);
        [connection handleLoss]; // the destroy may be what found a provider that is gone
    }
}

- (void) invalidate {
    if (!_invalidated) {
        // Closing a window with a key down (Command and W) leaves the key ups in a queue that is gone.
        [self releaseHeldKeys];
        [self releaseHeldButtons];
        _invalidated = YES;
        [self invalidateHost];
        [[self macConnection] orderWindowID: _windowId mode: kCGSOrderOut relativeTo: 0];
    }
    [super invalidate];
}

- (void) dealloc {
    if (!_invalidated)
        [self invalidateHost];
    // The windows an enlargement replaced were destroyed then; the memory of them is kept for a present that was in one.
    for (NSValue *retired in _retired)
        cgs_hwin_free([retired pointerValue]);
    [_retired release];
    if (_hwin != NULL)
        cgs_hwin_free(_hwin);
    [_title release];
    [super dealloc];
}

#pragma mark - Frame, order, title

// The window is made again for a frame that is larger than the maximum it was made with (hidden or shown). A present
// that is in the old window finds it destroyed; the next present goes to the new one, in full.
- (BOOL) recreateWithWidth: (uint32_t) width
                    height: (uint32_t) height
                      maxW: (uint32_t) maxW
                      maxH: (uint32_t) maxH
                     frame: (const dh_window_desc *) frameDesc {
    CGSMacOSDoorbell *doorbell = NULL;
    cgs_hwin *hwin = [self makeHostWindowWidth: width height: height maxW: maxW maxH: maxH doorbell: &doorbell];
    if (hwin == NULL)
        return NO;
    CGSConnectionMacOS *connection = [self macConnection];
    if (_title != nil) {
        const char *utf8 = [_title UTF8String];
        uint32_t bytes = cgs_utf8_cut(utf8, (uint32_t) strlen(utf8), TITLE_MAX_BYTES);
        int32_t titleStatus = cgs_hwin_set(hwin, DH_WSET_TITLE, NULL, utf8, bytes);
        if (cgs_host_status_is_loss(titleStatus)) {
            [connection removeDoorbell: doorbell];
            cgs_hwin_destroy(hwin);
            cgs_hwin_free(hwin);
            [connection noteStatus: titleStatus call: "dh_window_set(TITLE)"];
            return NO;
        }
        if (titleStatus != DH_OK)
            [connection noteStatus: titleStatus call: "dh_window_set(TITLE)"];
    }
    if (frameDesc != NULL) {
        int32_t frameStatus = cgs_hwin_set(hwin, DH_WSET_FRAME, frameDesc, NULL, 0);
        if (frameStatus != DH_OK) {
            [connection removeDoorbell: doorbell];
            cgs_hwin_destroy(hwin);
            cgs_hwin_free(hwin);
            [connection noteStatus: frameStatus call: "dh_window_set(FRAME)"];
            return NO;
        }
    }
    BOOL showGone = NO;
    if (_hostShown) {
        int32_t showStatus = cgs_hwin_set(hwin, DH_WSET_SHOW, NULL, NULL, 0);
        if (showStatus != DH_OK && showStatus != DH_E_HANDLE) {
            [connection removeDoorbell: doorbell];
            cgs_hwin_destroy(hwin);
            cgs_hwin_free(hwin);
            [connection noteStatus: showStatus call: "dh_window_set(SHOW)"];
            return NO;
        }
        if (showStatus == DH_E_HANDLE) {
            _hostShown = NO;
            showGone = YES;
        }
    }
    cgs_hwin *old = _hwin;
    CGSMacOSDoorbell *oldDoorbell = _doorbell;
    _doorbell = doorbell;
    __atomic_store_n(&_hwin, hwin, __ATOMIC_RELEASE);
    [self cancelRetryTimer];
    [connection removeDoorbell: oldDoorbell];
    cgs_hwin_destroy(old);
    if (_retired == nil)
        _retired = [NSMutableArray new];
    [_retired addObject: [NSValue valueWithPointer: old]];
    _ev.max_w = maxW;
    _ev.max_h = maxH;
    [connection handleLoss];
    // The events of the old queue are gone with it: a key or a button that was down will not come up.
    [self releaseHeldKeys];
    [self releaseHeldButtons];
    if (showGone) {
        [connection noteStatus: DH_E_HANDLE call: "dh_window_set(SHOW)"];
        [self hostWindowGone];
    }
    return YES;
}

- (BOOL) recreateWithWidth: (uint32_t) width height: (uint32_t) height maxW: (uint32_t) maxW maxH: (uint32_t) maxH {
    return [self recreateWithWidth: width height: height maxW: maxW maxH: maxH frame: NULL];
}

// The frame in Cocoa global points (bottom left of the main display, y up). A size above what the window was made for
// makes it again (hidden or shown), and is clamped only when it cannot be recreated, with the frame that holds reported
// to the UI layer.
- (void) notifySurfacesSizeAndScale {
    NSArray *surfaces = nil;
    @synchronized(_surfaces) {
        surfaces = [[_surfaces allValues] copy];
    }
    for (CGSSurface *surface in surfaces) {
        if ([surface isKindOfClass: [CGSSurfaceMacOS class]]) {
            [(CGSSurfaceMacOS *) surface updateWindowSize: _frame.size];
            [(CGSSurfaceMacOS *) surface updateBackingScalePct: _scalePct];
        }
    }
    [surfaces release];
}

- (CGError) applyFrame: (CGRect) frame {
    if (_invalidated || _hwin == NULL)
        return kCGErrorIllegalArgument;
    cgs_rect points = {frame.origin.x, frame.origin.y, MAX(frame.size.width, 1), MAX(frame.size.height, 1)};
    cgs_fit fit = cgs_frame_fit(points, _scalePct, _hwin->max_w, _hwin->max_h, 1);
    dh_window_desc desc;
    BOOL recreated = NO;
    if (fit.kind == CGS_FIT_RECREATE) {
        cgs_frame_to_host(points, _ev.main_max_y, _scalePct, &desc);
        desc.w = MIN(desc.w, fit.max_w);
        desc.h = MIN(desc.h, fit.max_h);
        recreated = [self recreateWithWidth: fit.w height: fit.h maxW: fit.max_w maxH: fit.max_h frame: &desc];
        if (!recreated)
            fit = cgs_frame_fit(points, _scalePct, _hwin->max_w, _hwin->max_h, 0);
    }
    BOOL clamped = fit.kind == CGS_FIT_CLAMP;
    if (clamped) {
        points.w = fit.w * 100.0 / _scalePct;
        points.h = fit.h * 100.0 / _scalePct;
        // The top edge of the clamped frame stays where the UI layer put it.
        points.y = frame.origin.y + frame.size.height - points.h;
    }
    if (!recreated) {
        cgs_frame_to_host(points, _ev.main_max_y, _scalePct, &desc);
        desc.w = MIN(desc.w, _hwin->max_w);
        desc.h = MIN(desc.h, _hwin->max_h);
        int32_t status = cgs_hwin_set(_hwin, DH_WSET_FRAME, &desc, NULL, 0);
        if (status != DH_OK) {
            // The frame that was stored stays, so what the UI layer believes is what the window had.
            [[self macConnection] noteStatus: status call: "dh_window_set(FRAME)"];
            return kCGErrorIllegalArgument;
        }
    }
    _frame = CGRectMake(points.x, points.y, points.w, points.h);
    _ev.frame = points;
    [self notifySurfacesSizeAndScale];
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
    if (![[self macConnection] getMainScalePct: &scale maxY: &maxY])
        return;
    _ev.main_max_y = maxY;
    // The y flip depends on the height of the main display, so the host is told the frame again.
    [self applyFrame: _frame];
}

- (CGError) orderWindow: (CGSWindowOrderingMode) place relativeTo: (CGSWindow *) window {
    if (_invalidated || _hwin == NULL)
        return kCGErrorIllegalArgument;
    CGSConnectionMacOS *connection = [self macConnection];
    CGSWindowID relativeId = window != nil ? window.windowId : 0;
    BOOL wasShown = _hostShown;
    [connection orderWindowID: _windowId mode: place relativeTo: relativeId];
    _shown = place != kCGSOrderOut;
    if (place == kCGSOrderOut) {
        _hostShown = NO;
        [self cancelRetryTimer];
        cgs_hwin_retry_cancel(_hwin);
    } else if (!cgs_order_needs_show(wasShown, (cgs_order_mode) place, (int32_t) relativeId)) {
        // Shown already, and the order does not ask for the front: the host has no other order than SHOW, which would bring
        // the window to the front and give it the keyboard again.
        return kCGSErrorSuccess;
    }
    int32_t status = cgs_hwin_set(_hwin, place == kCGSOrderOut ? DH_WSET_HIDE : DH_WSET_SHOW, NULL, NULL, 0);
    [connection noteStatus: status call: place == kCGSOrderOut ? "dh_window_set(HIDE)" : "dh_window_set(SHOW)"];
    // Only a SHOW the host took counts: after a failed one, the next order that is no order to the front tries SHOW again.
    if (place != kCGSOrderOut)
        _hostShown = status == DH_OK;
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

- (CGError) setStyle: (uint32_t) styleFlags {
    [super setStyle: styleFlags];
    uint32_t newStyle = hostStyleFromCGS(styleFlags);
    uint32_t newAlpha = (styleFlags & kCGSWindowStyleTransparent) ? DH_ALPHA_PREMUL : DH_ALPHA_OPAQUE_X;
    if (!_shown && !_invalidated && _hwin != NULL && (newStyle != _hostStyle || newAlpha != _hostAlpha)) {
        uint32_t oldStyle = _hostStyle, oldAlpha = _hostAlpha;
        _hostStyle = newStyle;
        _hostAlpha = newAlpha;
        cgs_rect points = {_frame.origin.x, _frame.origin.y, _frame.size.width, _frame.size.height};
        dh_window_desc desc;
        cgs_frame_to_host(points, _ev.main_max_y, _scalePct, &desc);
        uint32_t maxW = cgs_max_dim(points.w, desc.w), maxH = cgs_max_dim(points.h, desc.h);
        if (_hostStyle & DH_STYLE_RESIZABLE) {
            CGSize display = CGDisplayBounds(CGMainDisplayID()).size;
            maxW = MIN(MAX(maxW, (uint32_t) ceil(display.width * _scalePct / 100.0)), DH_WINDOW_MAX_DIM);
            maxH = MIN(MAX(maxH, (uint32_t) ceil(display.height * _scalePct / 100.0)), DH_WINDOW_MAX_DIM);
        }
        if (maxW > 0 && maxH > 0 && [self recreateWithWidth: desc.w height: desc.h maxW: maxW maxH: maxH])
            [self applyFrame: _frame];
        else {
            _hostStyle = oldStyle;
            _hostAlpha = oldAlpha;
        }
    }
    return kCGSErrorSuccess;
}

- (CGError) setRegion: (CGSRegionRef) region {
    if (_invalidated || _hwin == NULL || region == NULL)
        return kCGErrorIllegalArgument;
    CGRect rect;
    CGSRegionToRect(region, &rect);
    if (!(rect.size.width >= 1) || !(rect.size.height >= 1))
        return kCGErrorIllegalArgument;
    CGRect frame = CGRectMake(rect.origin.x, _ev.main_max_y - rect.origin.y - rect.size.height,
                              rect.size.width, rect.size.height);
    CGError err = [self applyFrame: frame];
    if (err == kCGSErrorSuccess)
        [self resizeContentsTo: _frame.size];
    return err;
}

- (CGSSurface *) createSurface {
    if (_invalidated)
        return nil;
    CGSSurfaceID surfaceID = atomic_fetch_add(&_nextSurfaceId, 1);
    CGSSurfaceMacOS *surface = [[CGSSurfaceMacOS alloc] initWithWindow: self surfaceID: surfaceID];
    if (surface == nil)
        return nil;
    @synchronized(_surfaces) {
        [_surfaces setObject: surface forKey: [NSNumber numberWithInt: surfaceID]];
    }
    [surface release];
    return surface;
}

typedef struct {
    NSData *data;
    size_t width, height, rowBytes;
} cgs_contents_copy;

static void copyContentsForPresent(const void *bytes, size_t rowBytes, CGSize size, void *context) {
    cgs_contents_copy *out = context;
    if (bytes == NULL || !(size.width >= 1) || !(size.height >= 1))
        return;
    size_t w = (size_t) size.width, h = (size_t) size.height;
    if (w > UINT32_MAX / 4 || rowBytes < w * 4 || h > UINT32_MAX / rowBytes)
        return;
    out->data = [[NSData alloc] initWithBytes: bytes length: h * rowBytes];
    if (out->data != nil) {
        out->width = w;
        out->height = h;
        out->rowBytes = rowBytes;
    }
}

- (void) presentRect: (CGRect) rect {
    if (_invalidated || __atomic_load_n(&_hwin, __ATOMIC_ACQUIRE) == NULL || CGRectIsEmpty(rect) || CGRectIsNull(rect))
        return;
    cgs_contents_copy copy = {nil, 0, 0, 0};
    [self withContentsFunction: copyContentsForPresent context: &copy];
    if (copy.data == nil)
        return;
    [self setPresentedBackingScale: 120 integerScale: 1 logicalSize: CGSizeMake(copy.width, copy.height)];
    [self presentBackingBytes: [copy.data bytes]
                        width: copy.width
                       height: copy.height
                  bytesPerRow: copy.rowBytes
                       damage: rect
                       opaque: !(_styleFlags & kCGSWindowStyleTransparent)
                        owner: copy.data];
    [copy.data release];
}

#pragma mark - Present

- (BOOL) presentBackingBytes: (const void *) bytes
                       width: (size_t) width
                      height: (size_t) height
                 bytesPerRow: (size_t) rowBytes
                      damage: (CGRect) damage
                      opaque: (BOOL) opaque
                       owner: (id) owner {
    // This may run on any thread, and a present can wait for 2 s: the window stays alive for the call, and the host
    // window is the one that was current when it began (an enlargement replaces it).
    cgs_hwin *hwin = __atomic_load_n(&_hwin, __ATOMIC_ACQUIRE);
    if (hwin == NULL || _invalidated || width > UINT32_MAX || height > UINT32_MAX || rowBytes > UINT32_MAX)
        return NO;
    [self retain];
    cgs_present_request request;
    memset(&request, 0, sizeof request);
    request.backing = (cgs_backing){bytes, owner, (uint32_t) width, (uint32_t) height, (uint32_t) rowBytes,
                                    _presentScalePct, 0};
    request.damage = (cgs_rect){damage.origin.x, damage.origin.y, damage.size.width, damage.size.height};
    cgs_present_outcome outcome;
    cgs_hwin_present(hwin, &request, &outcome);
    BOOL done = [self finishPresent: &outcome];
    [self release];
    return done;
}

- (BOOL) finishPresent: (const cgs_present_outcome *) outcome {
    CGSConnectionMacOS *connection = [self macConnection];
    if (outcome->gone_silently)
        return NO;
    if (outcome->precheck != CGS_PRECHECK_OK) {
        NSLog(@"macOS.backend: window %u: a backing that cannot be presented was refused (%d)", _windowId,
              (int) outcome->precheck);
        return NO;
    }
    if (outcome->called && outcome->cls != CGS_STATUS_TIMEOUT)
        [connection noteStatus: outcome->status call: "dh_present"];
    if (outcome->cancel_timer)
        [self cancelRetryTimerOnMain];
    switch (outcome->cls) {
    case CGS_STATUS_TIMEOUT:
        if (outcome->retry_ms > 0) {
            [self performSelectorOnMainThread: @selector(armRetryTimer:)
                                   withObject: [NSNumber numberWithInt: outcome->retry_ms]
                                waitUntilDone: NO
                                        modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
        } else if (outcome->retry_ms == CGS_RETRY_EXHAUSTED) {
            NSLog(@"macOS.backend: window %u is not being presented (provider holds the region lock)", _windowId);
            // The ping finds a provider that is gone, and dispatches whatever its queues hold.
            [connection performSelectorOnMainThread: @selector(pingProvider)
                                         withObject: nil
                                      waitUntilDone: NO
                                              modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
            [self performSelectorOnMainThread: @selector(drainEvents)
                                   withObject: nil
                                waitUntilDone: NO
                                        modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
        }
        return NO;
    case CGS_STATUS_HANDLE:
        [self performSelectorOnMainThread: @selector(hostWindowGone)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
        return NO;
    default:
        return outcome->ok;
    }
}

- (void) discardPresentedBacking {
    cgs_hwin *hwin = __atomic_load_n(&_hwin, __ATOMIC_ACQUIRE);
    if (hwin != NULL)
        cgs_hwin_discard(hwin);
}

- (void) setPresentedBackingScale: (uint32_t) scale120 integerScale: (int32_t) integerScale logicalSize: (CGSize) logicalSize {
    uint32_t scale = cgs_scale_pct_from_120(scale120);
    if (cgs_scale_pct_valid(scale))
        _presentScalePct = scale;
}

#pragma mark - The retry timer

- (void) armRetryTimer: (NSNumber *) milliseconds {
    // A present that timed out after the window was hidden retries nothing: there is nothing to show.
    if (_retryTimer != NULL || _invalidated || !_shown) {
        if (_hwin != NULL)
            cgs_hwin_retry_cancel(_hwin);
        return;
    }
    CFRunLoopTimerContext context = {0, self, NULL, NULL, NULL};
    _retryTimer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + [milliseconds intValue] / 1000.0, 0, 0, 0,
                                       retryTimerFired, &context);
    CFRunLoopAddTimer(CFRunLoopGetMain(), _retryTimer, kCFRunLoopCommonModes);
}

- (void) cancelRetryTimer {
    if (_retryTimer == NULL)
        return;
    CFRunLoopTimerInvalidate(_retryTimer);
    CFRelease(_retryTimer);
    _retryTimer = NULL;
}

- (void) cancelRetryTimerOnMain {
    if ([NSThread isMainThread])
        [self cancelRetryTimer];
    else
        [self performSelectorOnMainThread: @selector(cancelRetryTimer)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: NSRunLoopCommonModes]];
}

- (void) retryFired {
    [self cancelRetryTimer];
    if (_hwin == NULL || _invalidated)
        return;
    cgs_hwin_retry_fired(_hwin);
    cgs_present_outcome outcome;
    cgs_hwin_present_again(_hwin, &outcome);
    [self finishPresent: &outcome];
}

#pragma mark - Events from the host

- (void) drainEvents {
    if (_hwin == NULL || _invalidated)
        return;
    [self retain];
    // An event can enlarge a hidden window, which makes it again with another handle: the queue that was being drained
    // is then gone, and the answer HANDLE for it says nothing about the window.
    cgs_hwin *drained = _hwin;
    int32_t status = cgs_host_drain(drained->host, drained->handle, windowEvent, self);
    if (status == DH_E_HANDLE) {
        if (_hwin == drained && !_invalidated)
            [self hostWindowGone];
    } else if (status != DH_E_TIMEOUT) {
        [[self macConnection] noteStatus: status call: "dh_next_event"];
    }
    [self release];
}

// Every key still down is released when the window is lost, so that nothing stays pressed for AppKit.
- (void) releaseHeldKeys {
    cgs_action ups[CGS_KEY_CODE_MAX + 1];
    unsigned count = cgs_event_release_keys(&_ev, ups, CGS_KEY_CODE_MAX + 1);
    for (unsigned i = 0; i < count; i++)
        [self postAction: &ups[i]];
}

- (void) hostEvent: (const dh_event *) event {
    cgs_action action;
    cgs_event_decode(&_ev, event, &action);
    [self postAction: &action];
}

- (void) postAction: (const cgs_action *) actionPtr {
    cgs_action action = *actionPtr;
    switch (action.kind) {
    case CGS_ACTION_MOUSE:
        [[self macConnection] postMouseAction: &action forWindow: self];
        break;
    case CGS_ACTION_SCROLL:
        [[self macConnection] postScrollAction: &action forWindow: self];
        break;
    case CGS_ACTION_KEY:
        [[self macConnection] postKeyAction: &action forWindow: self];
        break;
    case CGS_ACTION_CLOSE: {
        CGSToplevelEvent close = {.kind = kCGSToplevelEventCloseRequested, .rect = CGRectNull};
        [self postToplevelEvent: &close];
        if (_carbonWindow)
            _CGSPostWindowEvent(kCGSWindowEventCloseRequested, _windowId, CGRectNull);
        break;
    }
    case CGS_ACTION_FOCUS: {
        CGSToplevelEvent focus = {.kind = action.focused ? kCGSToplevelEventFocusGained : kCGSToplevelEventFocusLost,
                                  .rect = CGRectNull};
        [self postToplevelEvent: &focus];
        if (_carbonWindow)
            _CGSPostWindowEvent(action.focused ? kCGSWindowEventActivated : kCGSWindowEventDeactivated,
                                _windowId, CGRectNull);
        break;
    }
    case CGS_ACTION_SCALE: {
        if (action.clamped)
            NSLog(@"macOS.backend: window %u: the host's new size is above the window's maximum", _windowId);
        _scalePct = action.scale_pct;
        [self notifySurfacesSizeAndScale];
        CGSToplevelEvent scale = {.kind = kCGSToplevelEventBackingScaleChanged, .rect = CGRectNull,
                                  .oldScale = action.old_scale_pct / 100.0};
        [self postToplevelEvent: &scale];
        break;
    }
    case CGS_ACTION_SIZE: {
        // The host tells the size only, so the top left corner is taken as unmoved. The host's window has the size
        // already: nothing is set.
        CGFloat top = _frame.origin.y + _frame.size.height;
        _frame.size = CGSizeMake(action.size_w * 100.0 / _scalePct, action.size_h * 100.0 / _scalePct);
        _frame.origin.y = top - _frame.size.height;
        _ev.frame = (cgs_rect){_frame.origin.x, _frame.origin.y, _frame.size.width, _frame.size.height};
        [self notifySurfacesSizeAndScale];
        CGSToplevelEvent size = {.kind = kCGSToplevelEventFrameChanged, .rect = _frame, .resized = true};
        [self postToplevelEvent: &size];
        if (_carbonWindow) {
            [self resizeContentsTo: _frame.size];
            CGRect cgRect;
            if ([self getRect: &cgRect] == kCGSErrorSuccess)
                _CGSPostWindowEvent(kCGSWindowEventBounds, _windowId, cgRect);
        }
        break;
    }
    case CGS_ACTION_MOVE: {
        // The host's window is there already: nothing is set.
        _frame.origin.x = action.move_x;
        _frame.origin.y = _ev.main_max_y - action.move_y - _frame.size.height;
        _ev.frame.x = _frame.origin.x;
        _ev.frame.y = _frame.origin.y;
        CGSToplevelEvent move = {.kind = kCGSToplevelEventFrameChanged, .rect = _frame};
        [self postToplevelEvent: &move];
        if (_carbonWindow) {
            CGRect cgRect;
            if ([self getRect: &cgRect] == kCGSErrorSuccess)
                _CGSPostWindowEvent(kCGSWindowEventBounds, _windowId, cgRect);
        }
        break;
    }
    case CGS_ACTION_LOG:
        if (cgs_event_first_of_type(&sLoggedWindowEventTypes, action.log_type))
            NSLog(@"macOS.backend: the host's event type %u of a window is ignored", action.log_type);
        break;
    default:
        break;
    }
}

// The provider no longer has the window: the UI layer is asked to close it, once.
- (void) hostWindowGone {
    if (_lostClosePosted)
        return;
    _lostClosePosted = YES;
    [self releaseHeldKeys];
    [self releaseHeldButtons];
    CGSToplevelEvent close = {.kind = kCGSToplevelEventCloseRequested, .rect = CGRectNull};
    [self postToplevelEvent: &close];
    if (_carbonWindow)
        _CGSPostWindowEvent(kCGSWindowEventCloseRequested, _windowId, CGRectNull);
}

// A tracking loop that waits for the mouse up ends with a synthesised one.
- (void) releaseHeldButtons {
    cgs_action ups[32];
    unsigned count = cgs_event_release_held(&_ev, ups, 32);
    for (unsigned i = 0; i < count; i++)
        [[self macConnection] postMouseAction: &ups[i] forWindow: self];
}

- (void) connectionLost {
    [self cancelRetryTimer];
    [[self macConnection] removeDoorbell: _doorbell];
    _doorbell = NULL;
    [self hostWindowGone];
}

@end
