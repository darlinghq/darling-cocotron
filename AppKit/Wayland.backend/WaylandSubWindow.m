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

#import "WaylandSubWindow.h"
#import "WaylandWindow.h"
#import "WaylandLibrary.h"
#import "WaylandProtocol.h"
#import "WaylandRender.h"
#import "WaylandColor.h"
#import <AppKit/NSColorSpace.h>
#import <QuartzCore/CALayer.h>
#import <OpenGL/CGLInternal.h>
#include <math.h>
#include <string.h>
#import "WaylandScale.h"

static void request(struct wl_proxy *proxy, uint32_t opcode, uint32_t flags) {
    union wl_argument args[] = {{.o = NULL}};
    WaylandMarshal(proxy, opcode, NULL, flags, args);
}
static void unsetViewportSource(struct wl_proxy *viewport) {
    int32_t unset = wl_fixed_from_int(-1);
    union wl_argument source[] = {{.f = unset}, {.f = unset}, {.f = unset}, {.f = unset}};
    WaylandMarshal(viewport, WP_VIEWPORT_SET_SOURCE, NULL, 0, source);
}
static void setViewportDestination(struct wl_proxy *viewport, CGSize size) {
    union wl_argument destination[] = {{.i = (int32_t) size.width}, {.i = (int32_t) size.height}};
    WaylandMarshal(viewport, WP_VIEWPORT_SET_DESTINATION, NULL, 0, destination);
}
// The largest subwindow dimension, in points and in allocated pixels, that is accepted. It
// matches the layer context's drawable bound (MAX_DRAWABLE_DIMENSION in QuartzCore) so a
// bogus frame is refused instead of reaching wl_egl_window_resize.
static const int32_t WaylandMaxSubWindowDimension = 16384;

static BOOL validFrameOrEmpty(CGRect frame) {
    return isfinite(frame.origin.x) && isfinite(frame.origin.y) &&
        fabs(frame.origin.x) <= INT32_MAX / 2 && fabs(frame.origin.y) <= INT32_MAX / 2 &&
        isfinite(frame.size.width) && isfinite(frame.size.height) &&
        frame.size.width >= 0 && frame.size.height >= 0 &&
        frame.size.width <= WaylandMaxSubWindowDimension &&
        frame.size.height <= WaylandMaxSubWindowDimension;
}

static BOOL validFrame(CGRect frame) {
    return validFrameOrEmpty(frame) && frame.size.width > 0 && frame.size.height > 0;
}

static void CreateColorObjects(WaylandColorManager *color, struct wl_proxy *surface,
                               struct wl_proxy **colorSurface,
                               struct wl_proxy **representationSurface,
                               struct wl_proxy **feedback) {
    if (color == NULL || surface == NULL)
        return;
    if (*colorSurface == NULL)
        *colorSurface = [color newColorSurfaceForSurface: surface];
    if (*representationSurface == NULL)
        *representationSurface = [color newRepresentationSurfaceForSurface: surface];
    if (*feedback == NULL)
        *feedback = [color newSurfaceFeedbackForSurface: surface];
}

static void DestroyColorObjects(WaylandColorManager *color, struct wl_proxy **colorSurface,
                                struct wl_proxy **representationSurface,
                                struct wl_proxy **feedback) {
    [color destroyColorSurface: *colorSurface];
    [color destroyRepresentationSurface: *representationSurface];
    [color destroySurfaceFeedback: *feedback];
    *colorSurface = NULL;
    *representationSurface = NULL;
    *feedback = NULL;
}

// Extended transfer functions carry values above the reference white, which is
// what a layer asking for EDR draws. Named PQ and HLG spaces already carry it.
static CGColorSpaceRef ExtendedSpaceForEDR(CGColorSpaceRef space, BOOL wantsEDR) {
    if (space == NULL)
        return NULL;
    if (!wantsEDR)
        return CGColorSpaceRetain(space);
    CFStringRef name = CGColorSpaceGetName(space);
    CFStringRef extended = NULL;
    if (name != NULL) {
        if (CFEqual(name, kCGColorSpaceSRGB) || CFEqual(name, kCGColorSpaceGenericRGB))
            extended = kCGColorSpaceExtendedSRGB;
        else if (CFEqual(name, kCGColorSpaceLinearSRGB))
            extended = kCGColorSpaceExtendedLinearSRGB;
        else if (CFEqual(name, kCGColorSpaceDisplayP3))
            extended = kCGColorSpaceExtendedDisplayP3;
        else if (CFEqual(name, kCGColorSpaceLinearDisplayP3))
            extended = kCGColorSpaceExtendedLinearDisplayP3;
        else if (CFEqual(name, kCGColorSpaceITUR_2020))
            extended = kCGColorSpaceExtendedITUR_2020;
        else if (CFEqual(name, kCGColorSpaceLinearITUR_2020))
            extended = kCGColorSpaceExtendedLinearITUR_2020;
    }
    CGColorSpaceRef result = extended != NULL ? CGColorSpaceCreateWithName(extended) : NULL;
    return result != NULL ? result : CGColorSpaceRetain(space);
}

// The Wayland objects of one Metal layer's surface.
@interface WaylandMetalSurface : NSObject {
@public
    struct wl_proxy *surface, *subsurface, *viewport;
    CAMetalLayer *layer; // not retained
    CGRect frame;
    NSUInteger sequence; // creation order, for layers that are not in one tree
}
@end
@implementation WaylandMetalSurface
@end

@implementation WaylandSubWindow
- (id) initWithParentWindow: (WaylandWindow *) parent frame: (CGRect) frame {
    if (!(self = [super init])) return nil;
    // A view often gets its layer before its size. An empty frame is accepted, as on the
    // other backends, and shows nothing (updateGeometry clips it) until it gets a size.
    if (!validFrameOrEmpty(frame)) { [self release]; return nil; }
    _parent = [parent retain]; _frame = frame; _clipRect = CGRectInfinite; _visible = YES;
    WaylandDisplay *display = [parent waylandDisplay];
    union wl_argument args[2] = {{.o = NULL}};
    _surface = WaylandCreateObject(display->_compositor, WP_COMPOSITOR_CREATE_SURFACE,
                                  &wl_surface_interface, args, 0, nil);
    if (display->_viewporter) {
        args[0].o = NULL; args[1].o = (struct wl_object *)_surface;
        _viewport = WaylandCreateObject(display->_viewporter, WP_VIEWPORTER_GET_VIEWPORT,
                                       &wp_viewport_interface, args, 0, nil);
    }
    if (_viewport) _fractionalScale = [display newFractionalScaleForSurface: _surface owner: (id)self];
    // Let AppKit hit-test child views using the parent's input coordinates.
    args[0].o = NULL;
    struct wl_proxy *region = WaylandCreateObject(display->_compositor, WP_COMPOSITOR_CREATE_REGION,
                                                  &wl_region_interface, args, 0, nil);
    args[0].o = (struct wl_object *) region;
    WaylandMarshal(_surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, args);
    request(region, WP_REGION_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    _eglWindow = WL.wl_egl_window_create((struct wl_surface *) _surface, 1, 1);
    if (!_eglWindow) { [self release]; return nil; }
    _drawablePixelSize = CGSizeMake(1, 1);
    WaylandViewportTrackerInit(&_viewportTracker, 0, 0);
    [self ensureColorObjects];
    [parent addSubwindow: self];
    [self updateGeometry];
    return self;
}
- (void) removeRole {
    _synchronized = NO;
    if (_subsurface) {
        request(_subsurface, WP_SUBSURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
        _subsurface = NULL;
    }
}
- (void) dealloc {
    NSMutableArray *surfaces = nil;
    @synchronized(self) {
        surfaces = _ownedMetalSurfaces;
        _ownedMetalSurfaces = nil;
        [_metalSurfaces release];
        _metalSurfaces = nil;
    }
    for (WaylandMetalSurface *metal in surfaces) {
        if (metal->viewport) {
            request(metal->viewport, WP_VIEWPORT_DESTROY, WL_MARSHAL_FLAG_DESTROY);
            metal->viewport = NULL;
        }
        if (metal->subsurface) {
            request(metal->subsurface, WP_SUBSURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
            metal->subsurface = NULL;
        }
        if (metal->surface) {
            request(metal->surface, WP_SURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
            metal->surface = NULL;
        }
        metal->layer = nil;
    }
    [surfaces release];
    [_edrLayers release];
    free(_drawnRects);
    [self destroyColorObjects];
    [_parent removeSubwindow: self];
    if (_eglWindow) WL.wl_egl_window_destroy(_eglWindow);
    [self removeRole];
    if (_fractionalScale) request(_fractionalScale, WP_FRACTIONAL_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    if (_viewport) request(_viewport, WP_VIEWPORT_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    if (_surface) request(_surface, WP_SURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    [[_parent waylandDisplay] flush];
    [_parent release];
    [super dealloc];
}
- (void *) nativeWindow { return _eglWindow; }
- (uint32_t) renderScale120 {
    return _fractionalScale ? (_preferredScale120 ? WaylandIntegralScale120(_preferredScale120) : [_parent renderScale120])
        : (uint32_t)MIN((uint64_t)[_parent bufferScale] * 120, UINT32_MAX);
}
- (CGFloat) backingScaleFactor { return [self renderScale120] / 120.0; }
- (void) preferredScaleChanged: (uint32_t) scale120 {
    if (!_fractionalScale || !scale120 || scale120 == _preferredScale120) return;
    _preferredScale120 = scale120; _needsScaleRedraw = YES; _scaleRedrawRequested = NO;
    if (_scaleUpdatePending) return;
    _scaleUpdatePending = YES;
    [[_parent waylandDisplay] performAfterDispatchTarget: self action: @selector(scaleUpdateDeferred) object: nil other: nil];
}
- (void) scaleUpdateDeferred {
    _scaleUpdatePending = NO;
    if (![_parent isInvalidated]) [self updateGeometry];
}
- (CGSize) drawablePixelSize { return _drawablePixelSize; }
- (void) updateGeometry {
    if (!_eglWindow) return;
    NSPoint offset = [_parent contentOffset];
    CGRect bounds = CGRectMake(offset.x, offset.y, [_parent frame].size.width, [_parent frame].size.height);
    CGRect full = CGRectMake(floor(_frame.origin.x + offset.x),
        floor([_parent frame].size.height - CGRectGetMaxY(_frame) + offset.y),
        ceil(_frame.size.width), ceil(_frame.size.height));
    // Surface extents and crop dimensions are integral logical pixels.
    bounds.size.width = floor(bounds.size.width); bounds.size.height = floor(bounds.size.height);
    // What the owner clips the frame to (a clip view above the view) is cropped like what lies beyond
    // the window; without a viewport the whole frame shows, as it does when it exceeds the window.
    // Test: tests/appkit-layer-window-clipped-to-clip-view.m
    CGRect shown = bounds;
    if (_viewport && !CGRectIsInfinite(_clipRect)) {
        CGRect clip = CGRectMake(_clipRect.origin.x + offset.x,
            [_parent frame].size.height - CGRectGetMaxY(_clipRect) + offset.y,
            _clipRect.size.width, _clipRect.size.height);
        shown = CGRectIsNull(_clipRect) ? CGRectNull : CGRectIntersection(shown, clip);
    }
    CGRect crop = CGRectIntersection(full, shown);
    int scale = [_parent bufferScale];
    int32_t width, height;
    BOOL allocatedSizeValid = WaylandScaleExtent((int32_t)full.size.width, [self renderScale120], WaylandMaxSubWindowDimension, &width) &&
        WaylandScaleExtent((int32_t)full.size.height, [self renderScale120], WaylandMaxSubWindowDimension, &height);
    _clipped = CGRectIsEmpty(crop) || !allocatedSizeValid;
    // Without viewporter, suppress partial children instead of drawing beyond
    // the parent's content/decorations. Fully contained children still work.
    if (!_viewport && !CGRectContainsRect(bounds, full)) _clipped = YES;
    _shownRect = shown;
    // The picture on the screen stays until the next one is drawn, however long that takes. Where it reaches out of what
    // is shown now, it is cropped with the commit that gives the window its new size (-cropBeforeParentCommitOfSize:);
    // without a viewport it cannot be cropped.
    // Test: tests/appkit-wayland-layer-window-shrink.m
    BOOL outside = !CGRectContainsRect(shown, _presentedRect);
    if (_clipped || (outside && !_viewport)) [self removeRole];
    if (_clipped) { _scaleRedrawRequested = NO; [[_parent waylandDisplay] flush]; return; }
    _fullRect = full;
    _pendingRect = crop;
    [self applyOpaqueRegion];
    if ([_parent waylandDisplay]->_compositorVersion >= 3) {
        union wl_argument scaling[] = {{.i = _viewport ? 1 : scale}};
        WaylandMarshal(_surface, WP_SURFACE_SET_BUFFER_SCALE, NULL, 0, scaling);
        _surfaceStatePending = YES;
    }
    if (_viewport && WaylandViewportTrackerOnResize(&_viewportTracker, width, height)) {
        // EGL can swap a pre-resize backbuffer smaller than the last committed crop.
        unsetViewportSource(_viewport);
        WaylandViewportTrackerMarkUnset(&_viewportTracker);
    }
    // The next buffer is shown as soon as it is swapped, not stretched to the size of the one before.
    if (outside && _subsurface)
        setViewportDestination(_viewport, _pendingRect.size);
    CGSize pixels = CGSizeMake(width, height);
    if (!CGSizeEqualToSize(pixels, _drawablePixelSize)) {
        _needsScaleRedraw = YES; _scaleRedrawRequested = NO;
    }
    _drawablePixelSize = pixels;
    // Not while a swap is under way: the size that -getCrop:tracker: has for the swap's buffer is taken before it.
    BOOL held = [self beginSurfaceChange];
    // Applied after the next swap while another thread draws.
    _CGLResizeWindowSurface(_eglWindow, (int)_drawablePixelSize.width, (int)_drawablePixelSize.height,
                            (void (*)(void *, int, int, int, int)) WL.wl_egl_window_resize);
    if (held)
        [self endSurfaceChange];
    if (_needsScaleRedraw && _visible && !_scaleRedrawRequested) {
        _scaleRedrawRequested = YES;
        [_parent scheduleSubwindowRedraw];
    }
    // No child commit here: crop/scale must apply with the matching EGL buffer.
    // No parent commit either: position changes belong to the post-swap flush.
}
// What the compositor may show without blending: the whole surface for an opaque subwindow, nothing otherwise.
// The region is part of the surface's pending state, so it takes effect with the commit of the next swap.
- (void) applyOpaqueRegion {
    if (_surface == NULL)
        return;
    struct wl_proxy *region = NULL;
    if (_opaque && _pendingRect.size.width >= 1 && _pendingRect.size.height >= 1) {
        union wl_argument args[1] = {{.o = NULL}};
        region = WaylandCreateObject([_parent waylandDisplay]->_compositor, WP_COMPOSITOR_CREATE_REGION,
                                     &wl_region_interface, args, 0, nil);
        union wl_argument add[4] = {{.i = 0}, {.i = 0}, {.i = (int32_t) _pendingRect.size.width},
                                    {.i = (int32_t) _pendingRect.size.height}};
        WaylandMarshal(region, WP_REGION_ADD, NULL, 0, add);
    }
    union wl_argument set[1] = {{.o = (struct wl_object *) region}};
    WaylandMarshal(_surface, WP_SURFACE_SET_OPAQUE_REGION, NULL, 0, set);
    _surfaceStatePending = YES;
    if (region != NULL)
        request(region, WP_REGION_DESTROY, WL_MARSHAL_FLAG_DESTROY);
}
- (void) setOpaque: (BOOL) opaque {
    if (_opaque == opaque)
        return;
    _opaque = opaque;
    [self applyOpaqueRegion];
    [[_parent waylandDisplay] flush];
}
- (void) setFrame: (CGRect) frame {
    // An empty frame hides the content until the next nonempty one.
    if (!validFrameOrEmpty(frame)) return;
    _frame = frame; [self updateGeometry];
    // They are placed from the parent's height and this frame, and a layer that got its new frame first does not ask again.
    // The parent is not committed here: a configure may be being applied. The position takes effect with the commit
    // that shows the window at its new size.
    for (WaylandMetalSurface *metal in [self metalSurfaces])
        [self placeMetalSurface: metal frame: metal->frame commitParent: NO];
}
- (void) setClipRect: (CGRect) clip {
    if (CGRectEqualToRect(clip, _clipRect)) return;
    _clipRect = clip; [self updateGeometry];
}
- (void) hide {
    _visible = NO;
    _scaleRedrawRequested = NO;
    [self removeRole];
    [self detachMetalSubsurfaces];
    if ([_parent takesMouseWhereDrawn])
        [_parent commitDrawnRects];
    [[_parent waylandDisplay] flush];
}
- (void) show {
    _visible = YES;
    [self updateGeometry];
    [self attachMetalSubsurfaces];
}
- (struct wl_proxy *) presentedSurface { return _subsurface ? _surface : NULL; }
- (void) placeAboveSurface: (struct wl_proxy *) surface {
    union wl_argument args[] = {{.o = (struct wl_object *)surface}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_PLACE_ABOVE, NULL, 0, args);
}
- (BOOL) requiresMainThreadPresentation { return NO; }
// In the parent's surface.
- (CGPoint) placeOfMetalSurface: (WaylandMetalSurface *) metal {
    NSPoint offset = [_parent contentOffset];
    CGRect inParent = CGRectOffset(metal->frame, _frame.origin.x, _frame.origin.y);
    return CGPointMake(floor(inParent.origin.x + offset.x),
                       floor([_parent frame].size.height - CGRectGetMaxY(inParent) + offset.y));
}

- (BOOL) wantsDrawnMask { return [_parent takesMouseWhereDrawn]; }
- (void) setDrawnMask: (const uint8_t *) mask cell: (size_t) cell drawableSize: (CGSize) size swapFollows: (BOOL) swapFollows {
    // One of a drawable that has another size by now says nothing.
    if (mask != NULL && !CGSizeEqualToSize(size, _drawablePixelSize))
        return;
    free(_drawnRects);
    _drawnRects = NULL;
    _drawnRectsSize = size;
    if (mask != NULL)
        _drawnRects = CGSDrawnMaskCopyRects(mask, ((size_t) size.width + cell - 1) / cell, ((size_t) size.height + cell - 1) / cell,
                                            (double) cell * _fullRect.size.width / size.width, &_drawnRectCount);
    if (!swapFollows)
        [_parent commitDrawnRects];
}
static void appendDrawnRect(NSMutableData *rects, CGRect rect) {
    if (CGRectIsEmpty(rect))
        return;
    CGSDrawnRect drawn = {(int32_t) rect.origin.x, (int32_t) rect.origin.y, (int32_t) rect.size.width, (int32_t) rect.size.height};
    [rects appendBytes: &drawn length: sizeof(drawn)];
}
- (void) appendDrawnRectsTo: (NSMutableData *) rects {
    const BOOL known = _drawnRects != NULL && CGSizeEqualToSize(_drawnRectsSize, _drawablePixelSize);
    if (_subsurface != NULL && !known)
        appendDrawnRect(rects, _presentedRect);
    for (size_t i = 0; _subsurface != NULL && known && i < _drawnRectCount; i++) {
        CGSDrawnRect *drawn = &_drawnRects[i];
        appendDrawnRect(rects, CGRectIntersection(_presentedRect, CGRectMake(_fullRect.origin.x + drawn->x,
            _fullRect.origin.y + drawn->y, drawn->width, drawn->height)));
    }
    // What a Metal layer's surface shows is not known here: all of it counts.
    for (WaylandMetalSurface *metal in [self metalSurfaces]) {
        CGPoint origin = [self placeOfMetalSurface: metal];
        if (metal->subsurface != NULL)
            appendDrawnRect(rects, CGRectMake(origin.x, origin.y, ceil(metal->frame.size.width), ceil(metal->frame.size.height)));
    }
}
- (uint32_t) refreshMillihertz { return [_parent refreshMillihertz]; }

#pragma mark - Color management

- (void) ensureColorObjects {
    WaylandColorManager *color = [[_parent waylandDisplay] colorManager];
    CreateColorObjects(color, _surface, &_colorSurface, &_representationSurface, &_surfaceFeedback);
}

- (void) destroyColorObjects {
    WaylandColorManager *color = [[_parent waylandDisplay] colorManager];
    DestroyColorObjects(color, &_colorSurface, &_representationSurface, &_surfaceFeedback);
}

// The preferred description of the compositor for this subwindow's surface, or the parent's.
- (NSDictionary *) colorInfoForFeedback: (struct wl_proxy *) feedback {
    WaylandColorManager *color = [[_parent waylandDisplay] colorManager];
    NSDictionary *info = feedback != NULL ? [color preferredInfoForFeedback: feedback] : nil;
    if (info == nil)
        info = [color preferredInfoForFeedback: [_parent surfaceFeedback]];
    return info;
}

- (void) updateSurfaceColor {
    WaylandColorManager *color = [[_parent waylandDisplay] colorManager];
    if (color == NULL || _colorSurface == NULL || _surface == NULL)
        return;
    CGColorSpaceRef space = ExtendedSpaceForEDR([[_parent contentColorSpace] CGColorSpace],
                                                [_edrLayers anyObject] != nil);
    if (space == NULL)
        return;
    NSDictionary *info = [self colorInfoForFeedback: _surfaceFeedback];
    WaylandColorHDRMetadata metadata = [color hdrMetadataForColorInfo: info space: space];
    [color setColorSpace: space
         renderingIntent: WP_COLOR_RENDER_INTENT_PERCEPTUAL
              hdrMetadata: &metadata
                onSurface: _colorSurface];
    _surfaceStatePending = YES;
    CGColorSpaceRelease(space);
}

- (BOOL) preferredColorInfoChangedForFeedback: (struct wl_proxy *) feedback {
    if (feedback != NULL && feedback == _surfaceFeedback) {
        [self updateSurfaceColor];
        return YES;
    }
    return NO;
}

- (void) colorManagerAvailable {
    [self ensureColorObjects];
    [self updateSurfaceColor];
}

- (void) setWantsExtendedDynamicRangeContent: (BOOL) wants forLayer: (id) layer {
    if (layer == nil)
        return;
    if (_edrLayers == nil)
        _edrLayers = [[NSHashTable weakObjectsHashTable] retain];
    if (wants)
        [_edrLayers addObject: layer];
    else
        [_edrLayers removeObject: layer];
    [self updateSurfaceColor];
    [[_parent waylandDisplay] flush];
}

// EGL attaches a buffer to the surface and commits it in separate requests, on the thread that swaps. A crop and a commit of
// this thread that came between them would apply to a buffer whose size is not known here, and a crop that reaches out of
// the buffer ends the connection. So they are made while no swap is under way. A swap does not wait for the display
// (OpenGL paces it before), so the wait is short; the limit is for one that hangs all the same.
// Test: tests/appkit-wayland-opengl-resize-thread.m
- (BOOL) beginSurfaceChange {
    return _CGLBeginWindowSurfaceChange(_eglWindow, 100);
}

- (void) endSurfaceChange {
    _CGLEndWindowSurfaceChange(_eglWindow);
}

typedef struct {
    int width, height; // of the buffer that was attached last
    int32_t x, y, w, h; // the part of it that is shown, in 1/256 pixel
    int needsCommit, needsTrailingUnset;
} WaylandDrawableCrop;

- (BOOL) getCrop: (WaylandDrawableCrop *) crop tracker: (WaylandSwapchainViewportTracker *) tracker {
    // wl_egl_window_get_attached_size() says the size of the last buffer, but some EGL platform libraries (NVIDIA's
    // egl-wayland 1.x) report the window's new size from wl_egl_window_resize() on, while the buffers attached are
    // still of the old one, and a viewport source taken from it reaches out of them, which is a protocol error. So
    // the size is that of the surface as it was swapped, where CGL knows it.
    // Test: tests/appkit-opengl-update-second-thread.m on that library.
    if (!_CGLGetWindowBufferSize(_eglWindow, &crop->width, &crop->height))
        WL.wl_egl_window_get_attached_size(_eglWindow, &crop->width, &crop->height);
    if (!WaylandScaleCrop((int32_t)_fullRect.size.width, crop->width,
            (int32_t)(_pendingRect.origin.x - _fullRect.origin.x),
            (int32_t)(CGRectGetMaxX(_pendingRect) - _fullRect.origin.x), &crop->x, &crop->w) ||
        !WaylandScaleCrop((int32_t)_fullRect.size.height, crop->height,
            (int32_t)(_pendingRect.origin.y - _fullRect.origin.y),
            (int32_t)(CGRectGetMaxY(_pendingRect) - _fullRect.origin.y), &crop->y, &crop->h))
        return NO;
    WaylandViewportTrackerOnFlush(tracker, crop->width, crop->height, crop->x, crop->y, crop->w, crop->h,
        (int32_t)_pendingRect.size.width, (int32_t)_pendingRect.size.height,
        _surfaceStatePending ? 1 : 0, &crop->needsCommit, &crop->needsTrailingUnset);
    return YES;
}

// Rendering and swapping the EGL surface may happen on any thread, as on the other
// backends: the EGL platform has its own event queue for the surface, and the
// wl_egl_window is only resized by updateGeometry (main thread), which EGL picks up at the
// next swap. What follows a swap (crop, position, stacking, the parent's commit) uses
// state owned by the main thread, so a swap on another thread asks the main thread to do it.
// Requests made before the main thread gets to it are merged; it presents the latest
// geometry, and the parent's commit applies the newest cached buffer.
- (BOOL) prepareForParentCommit {
    if (!_visible || _clipped || !_eglWindow || [_parent isInvalidated])
        return NO;
    struct wl_proxy *parentSurface = [_parent ensureSurface];
    if (!parentSurface)
        return NO;
    if (_viewport) {
        // The frames that follow each other with the same size and place change nothing here, and wait for nothing.
        WaylandSwapchainViewportTracker tracker = _viewportTracker;
        WaylandDrawableCrop crop;
        BOOL valid = [self getCrop: &crop tracker: &tracker];
        BOOL changes = !valid || crop.needsCommit || crop.needsTrailingUnset;
        // Without its turn the crop is left to the flush that follows the swap which is under way.
        if (changes && ![self beginSurfaceChange])
            return NO;
        // The swap that was waited for may have attached a buffer of another size.
        if (changes) {
            tracker = _viewportTracker;
            valid = [self getCrop: &crop tracker: &tracker];
        }
        if (valid)
            _viewportTracker = tracker;
        if (valid && crop.needsCommit) {
            [self synchronizeWithParent];
            union wl_argument source[] = {{.f = crop.x}, {.f = crop.y}, {.f = crop.w}, {.f = crop.h}};
            WaylandMarshal(_viewport, WP_VIEWPORT_SET_SOURCE, NULL, 0, source);
            setViewportDestination(_viewport, _pendingRect.size);
            request(_surface, WP_SURFACE_COMMIT, 0);
        }
        if (valid && crop.needsTrailingUnset) {
            // While a smaller pre-resize backbuffer can still swap, the source is unset for EGL's next commit.
            unsetViewportSource(_viewport);
            WaylandViewportTrackerMarkUnset(&_viewportTracker);
        }
        if (changes)
            [self endSurfaceChange];
        if (!valid) {
            NSLog(@"Cannot crop Wayland drawable with attached size %dx%d", crop.width, crop.height);
            [self removeRole];
            return NO;
        }
    }
    _surfaceStatePending = NO;
    if (!_subsurface) {
        union wl_argument args[] = {{.o = NULL}, {.o = (struct wl_object *)_surface},
                                    {.o = (struct wl_object *)parentSurface}};
        _subsurface = WaylandCreateObject([_parent waylandDisplay]->_subcompositor,
            WP_SUBCOMPOSITOR_GET_SUBSURFACE, &wl_subsurface_interface, args, 0, nil);
        _synchronized = YES;
    } else if (!CGRectEqualToRect(_presentedRect, _pendingRect)) {
        [self synchronizeWithParent];
    }
    union wl_argument position[] = {{.i = (int)_pendingRect.origin.x}, {.i = (int)_pendingRect.origin.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    _presentedRect = _pendingRect;
    // The caller invokes flush only after a successful drawable swap. A queued
    // preference still needs its geometry/redraw pass; don't consume it here.
    if (!_scaleUpdatePending) _needsScaleRedraw = NO;
    _scaleRedrawRequested = NO;
    return YES;
}

// The subsurface is synchronized only while the main thread changes its geometry, so that
// the parent's commit presents the cached buffer, crop, scale and position as one
// transaction, and desynchronized otherwise: a swap on another thread is then shown, and
// its buffers released, without the main thread, which may be waiting for that thread.
// Test: tests/appkit-opengl-swap-while-main-thread-waits.m
- (void) synchronizeWithParent {
    if (!_subsurface || _synchronized)
        return;
    request(_subsurface, WP_SUBSURFACE_SET_SYNC, 0);
    _synchronized = YES;
}

// The window is about to be committed with this size while the picture on the screen is still one that was drawn for a larger
// one. The part that remains is shown until the next picture: the crop is cached by the synchronized subsurface and takes
// effect with the parent's commit.
- (void) cropBeforeParentCommitOfSize: (CGSize) size {
    if (!_subsurface || !_viewport || CGRectEqualToRect(_presentedRect, _pendingRect))
        return;
    NSSize current = [_parent logicalSurfaceSize];
    CGRect shown = size.width == current.width && size.height == current.height
        ? _shownRect : CGRectMake(0, 0, size.width, size.height);
    if (CGRectContainsRect(shown, _presentedRect))
        return;
    CGRect crop = CGRectIntersection(_presentedRect, shown);
    // Another thread may swap a smaller buffer before the commit below. A crop that reaches out of it is a protocol error,
    // so only one that fits every buffer that can still come is used.
    if (CGRectIsEmpty(crop)) {
        [self removeRole];
        return;
    }
    WaylandSwapchainViewportTracker *t = &_viewportTracker;
    int32_t x, y, w, h;
    if (!WaylandScalePart(t->committedSrcX, t->committedSrcW, (int32_t) _presentedRect.size.width,
                          (int32_t) (crop.origin.x - _presentedRect.origin.x), (int32_t) crop.size.width, &x, &w) ||
        !WaylandScalePart(t->committedSrcY, t->committedSrcH, (int32_t) _presentedRect.size.height,
                          (int32_t) (crop.origin.y - _presentedRect.origin.y), (int32_t) crop.size.height, &y, &h) ||
        !WaylandViewportTrackerFits(t, x, y, w, h)) {
        [self removeRole];
        return;
    }
    if (![self beginSurfaceChange]) {
        [self removeRole];
        return;
    }
    [self synchronizeWithParent];
    union wl_argument source[] = {{.f = x}, {.f = y}, {.f = w}, {.f = h}};
    WaylandMarshal(_viewport, WP_VIEWPORT_SET_SOURCE, NULL, 0, source);
    setViewportDestination(_viewport, crop.size);
    request(_surface, WP_SURFACE_COMMIT, 0);
    union wl_argument position[] = {{.i = (int32_t) crop.origin.x}, {.i = (int32_t) crop.origin.y}};
    WaylandMarshal(_subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    _presentedRect = crop;
    t->committedSrcX = x; t->committedSrcY = y; t->committedSrcW = w; t->committedSrcH = h;
    t->committedDestW = (int32_t) crop.size.width; t->committedDestH = (int32_t) crop.size.height;
    // Pending for the commit of the next swap, whose buffer has another size.
    unsetViewportSource(_viewport);
    WaylandViewportTrackerMarkUnset(t);
    setViewportDestination(_viewport, _pendingRect.size);
    [self endSurfaceChange];
}

- (void) parentSurfaceCommitted {
    if (!_subsurface || !_synchronized)
        return;
    request(_subsurface, WP_SUBSURFACE_SET_DESYNC, 0);
    _synchronized = NO;
}

// Only drains queued off-thread swaps (_flushPending): steady-state swaps keep
// sourceUnsetPending == 0, while pre-convergence shrinks still arm unset for safety.
- (BOOL) flushPendingBeforeParentCommit {
    if (!__atomic_exchange_n(&_flushPending, 0, __ATOMIC_ACQ_REL))
        return NO;
    return [self prepareForParentCommit];
}

- (void) commitOnMainThread {
    if (![self prepareForParentCommit])
        return;
    struct wl_proxy *parentSurface = [_parent ensureSurface];
    [_parent commitParentSurface: parentSurface];
    [[_parent waylandDisplay] flush];
}

- (void) flush {
    if (![NSThread isMainThread]) {
        if (__atomic_exchange_n(&_flushPending, 1, __ATOMIC_ACQ_REL)) return;
        [self retain];
        [self performSelectorOnMainThread: @selector(flushOnMainThread) withObject: nil waitUntilDone: NO
                                    modes: [NSArray arrayWithObject: (NSString *) kCFRunLoopCommonModes]];
        return;
    }
    __atomic_store_n(&_flushPending, 0, __ATOMIC_RELEASE);
    [self commitOnMainThread];
}

- (void) flushOnMainThread {
    if (__atomic_exchange_n(&_flushPending, 0, __ATOMIC_ACQ_REL))
        [self commitOnMainThread];
    [self release];
}

// A Metal layer's surface is a desynchronized subsurface of the parent window, above this
// window's own subsurface, where the layer is in the tree. Its buffers come from the
// Vulkan swapchain; only the place and size are set here.

- (CGSize) pixelSizeForMetalSurfaceFrame: (CGRect) frame {
    int32_t width, height;
    uint32_t scale = [self renderScale120];
    if (!WaylandScaleExtent((int32_t) ceil(frame.size.width), scale, WaylandMaxSubWindowDimension, &width) ||
        !WaylandScaleExtent((int32_t) ceil(frame.size.height), scale, WaylandMaxSubWindowDimension, &height))
        return CGSizeMake(1, 1);
    return CGSizeMake(width, height);
}

- (void) placeMetalSurface: (WaylandMetalSurface *) metal frame: (CGRect) frame {
    [self placeMetalSurface: metal frame: frame commitParent: YES];
}

- (void) placeMetalSurface: (WaylandMetalSurface *) metal frame: (CGRect) frame commitParent: (BOOL) commitParent {
    metal->frame = frame;
    if ([_parent isInvalidated])
        return;
    if (metal->subsurface) {
        CGPoint place = [self placeOfMetalSurface: metal];
        union wl_argument position[] = {{.i = (int32_t) place.x}, {.i = (int32_t) place.y}};
        WaylandMarshal(metal->subsurface, WP_SUBSURFACE_SET_POSITION, NULL, 0, position);
    }

    WaylandDisplay *display = [_parent waylandDisplay];
    if (metal->viewport) {
        union wl_argument destination[] = {{.i = (int32_t) ceil(frame.size.width)},
                                          {.i = (int32_t) ceil(frame.size.height)}};
        WaylandMarshal(metal->viewport, WP_VIEWPORT_SET_DESTINATION, NULL, 0, destination);
    }
    if (display->_compositorVersion >= 3) {
        union wl_argument scaling[] = {{.i = metal->viewport ? 1 : [_parent bufferScale]}};
        WaylandMarshal(metal->surface, WP_SURFACE_SET_BUFFER_SCALE, NULL, 0, scaling);
    }
    // the position and the stacking apply with the parent's commit
    struct wl_proxy *parentSurface = commitParent ? [_parent ensureSurface] : NULL;
    if (parentSurface)
        [_parent commitParentSurface: parentSurface];
    [display flush];
}

- (void) describeMetalSurface: (WaylandMetalSurface *) metal
                        frame: (CGRect) frame
                      surface: (CANativeSurface *) surface {
    surface->kind = CANativeSurfaceKindWayland;
    surface->display = [_parent waylandDisplay]->_wlDisplay;
    surface->window = 0;
    surface->surface = metal->surface;
    surface->pixelSize = [self pixelSizeForMetalSurfaceFrame: frame];
}

// The role of a Metal layer's surface: a desynchronized subsurface of the parent window, which
// is destroyed (unmapping the surface) while this subwindow is hidden. The surface keeps the
// last frame it was given, so showing the subwindow again shows it.
- (void) attachSubsurfaceOfMetalSurface: (WaylandMetalSurface *) metal {
    if ([_parent isInvalidated])
        return;
    struct wl_proxy *parentSurface = [_parent ensureSurface];
    WaylandDisplay *display = [_parent waylandDisplay];
    if (metal->subsurface || !parentSurface || !display->_subcompositor)
        return;
    union wl_argument sub[] = {{.o = NULL}, {.o = (struct wl_object *) metal->surface},
                               {.o = (struct wl_object *) parentSurface}};
    metal->subsurface = WaylandCreateObject(display->_subcompositor, WP_SUBCOMPOSITOR_GET_SUBSURFACE,
                                            &wl_subsurface_interface, sub, 0, nil);
    // frames are shown as the swapchain presents them, not with the parent's commits
    request(metal->subsurface, WP_SUBSURFACE_SET_DESYNC, 0);
}

- (void) detachMetalSubsurfaces {
    BOOL any = NO;
    @synchronized(self) {
        for (CAMetalLayer *layer in [[_metalSurfaces keyEnumerator] allObjects]) {
            WaylandMetalSurface *metal = [_metalSurfaces objectForKey: layer];
            if (metal->subsurface) {
                request(metal->subsurface, WP_SUBSURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
                metal->subsurface = NULL;
                any = YES;
            }
        }
    }
    if (any && ![_parent isInvalidated]) {
        struct wl_proxy *parentSurface = [_parent ensureSurface];
        if (parentSurface)
            [_parent commitParentSurface: parentSurface];
    }
    [[_parent waylandDisplay] flush];
}

- (void) parentSurfaceWillBeReplaced {
    [self removeRole];
    [self detachMetalSubsurfaces];
}

// An EGL child's subsurface is made again by its next swap (see -flush); a Metal layer's at once.
- (void) parentSurfaceReplaced {
    if (_visible && ![_parent isInvalidated])
        [self attachMetalSubsurfaces];
}

- (void) attachMetalSubsurfaces {
    if ([_parent isInvalidated])
        return;
    for (WaylandMetalSurface *metal in [self metalSurfaces]) {
        [self attachSubsurfaceOfMetalSurface: metal];
        [self placeMetalSurface: metal frame: metal->frame];
    }
}

- (NSArray *) metalSurfaces {
    @synchronized(self) {
        return [[_metalSurfaces objectEnumerator] allObjects];
    }
}

// The layers' order in the layer tree: the one that is earlier among its siblings, or the
// ancestor, is below.
static NSArray *layerPath(id layer) {
    NSMutableArray *path = [NSMutableArray array];
    for (; layer != nil; layer = [layer superlayer])
        [path insertObject: layer atIndex: 0];
    return path;
}

static NSComparisonResult compareLayerOrder(WaylandMetalSurface *a, WaylandMetalSurface *b, void *unused) {
    NSArray *pathA = layerPath((id) a->layer), *pathB = layerPath((id) b->layer);
    NSUInteger i = 0;
    while (i < [pathA count] && i < [pathB count] && [pathA objectAtIndex: i] == [pathB objectAtIndex: i])
        i++;
    if (i == [pathA count] || i == [pathB count])
        return i == [pathA count] ? (i == [pathB count] ? NSOrderedSame : NSOrderedAscending) : NSOrderedDescending;
    if (i == 0)
        return a->sequence < b->sequence ? NSOrderedAscending : NSOrderedDescending;
    NSArray *siblings = [[pathA objectAtIndex: i - 1] sublayers];
    NSUInteger indexA = [siblings indexOfObjectIdenticalTo: [pathA objectAtIndex: i]];
    NSUInteger indexB = [siblings indexOfObjectIdenticalTo: [pathB objectAtIndex: i]];
    return indexA < indexB ? NSOrderedAscending : (indexA > indexB ? NSOrderedDescending : NSOrderedSame);
}

// Places the Metal layers' surfaces above `below`, in the order of the layers in the tree, and
// returns the topmost surface.
- (struct wl_proxy *) stackMetalSurfacesAbove: (struct wl_proxy *) below {
    NSMutableArray *surfaces = [NSMutableArray array];
    @synchronized(self) {
        for (CAMetalLayer *layer in [[_metalSurfaces keyEnumerator] allObjects]) {
            WaylandMetalSurface *metal = [_metalSurfaces objectForKey: layer];
            if (metal->subsurface && metal->layer != nil)
                [surfaces addObject: metal];
        }
        [surfaces sortUsingFunction: (NSInteger (*)(id, id, void *)) compareLayerOrder context: NULL];
    }
    for (WaylandMetalSurface *metal in surfaces) {
        union wl_argument args[] = {{.o = (struct wl_object *) below}};
        WaylandMarshal(metal->subsurface, WP_SUBSURFACE_PLACE_ABOVE, NULL, 0, args);
        below = metal->surface;
    }
    return below;
}

- (BOOL) metalSurfacePresentsCanStall {
    return ![[[_parent waylandDisplay] renderManager] hasFifoManager];
}

- (BOOL) createMetalSurface: (CANativeSurface *) surface
                   forLayer: (CAMetalLayer *) layer
                      frame: (CGRect) frame {
    WaylandMetalSurface *existing = nil;
    @synchronized(self) {
        if (_metalSurfaces == nil)
            _metalSurfaces = [[NSMapTable mapTableWithWeakToStrongObjects] retain];
        if (_ownedMetalSurfaces == nil)
            _ownedMetalSurfaces = [[NSMutableArray alloc] init];
        existing = [[_metalSurfaces objectForKey: layer] retain];
    }
    if (existing != nil) {
        [existing release];
        return [self updateMetalSurface: surface forLayer: layer frame: frame];
    }
    if (!validFrame(frame) || [_parent isInvalidated])
        return NO;
    WaylandDisplay *display = [_parent waylandDisplay];
    struct wl_proxy *parentSurface = [_parent ensureSurface];
    if (!parentSurface || !display->_subcompositor)
        return NO;

    WaylandMetalSurface *metal = [[[WaylandMetalSurface alloc] init] autorelease];
    union wl_argument args[3] = {{.o = NULL}};
    metal->surface = WaylandCreateObject(display->_compositor, WP_COMPOSITOR_CREATE_SURFACE,
                                         &wl_surface_interface, args, 0, nil);
    if (metal->surface == NULL)
        return NO;
    if (display->_viewporter) {
        args[0].o = NULL; args[1].o = (struct wl_object *) metal->surface;
        metal->viewport = WaylandCreateObject(display->_viewporter, WP_VIEWPORTER_GET_VIEWPORT,
                                              &wp_viewport_interface, args, 0, nil);
    }
    // the layer's pixels do not take input of their own: the parent's hit-testing applies
    args[0].o = NULL;
    struct wl_proxy *region = WaylandCreateObject(display->_compositor, WP_COMPOSITOR_CREATE_REGION,
                                                  &wl_region_interface, args, 0, nil);
    if (region != NULL) {
        args[0].o = (struct wl_object *) region;
        WaylandMarshal(metal->surface, WP_SURFACE_SET_INPUT_REGION, NULL, 0, args);
        request(region, WP_REGION_DESTROY, WL_MARSHAL_FLAG_DESTROY);
    }
    metal->layer = layer;
    static NSUInteger sequence;
    metal->sequence = ++sequence;
    if (_visible)
        [self attachSubsurfaceOfMetalSurface: metal];

    @synchronized(self) {
        [_metalSurfaces setObject: metal forKey: layer];
        [_ownedMetalSurfaces addObject: metal];
    }
    [self placeMetalSurface: metal frame: frame];
    [self describeMetalSurface: metal frame: frame surface: surface];
    return YES;
}

- (BOOL) updateMetalSurface: (CANativeSurface *) surface
                   forLayer: (CAMetalLayer *) layer
                      frame: (CGRect) frame {
    WaylandMetalSurface *metal = nil;
    @synchronized(self) {
        metal = [[_metalSurfaces objectForKey: layer] retain];
    }
    if (metal == nil || !validFrame(frame) || [_parent isInvalidated]) {
        [metal release];
        return NO;
    }
    [self placeMetalSurface: metal frame: frame];
    [self describeMetalSurface: metal frame: frame surface: surface];
    [metal release];
    return YES;
}

- (void) clearMetalSurfaceLayer: (CAMetalLayer *) layer {
    @synchronized(self) {
        WaylandMetalSurface *metal = [_metalSurfaces objectForKey: layer];
        if (metal != nil) {
            metal->layer = nil;
            [_metalSurfaces removeObjectForKey: layer];
        }
    }
}

- (void) releaseMetalSurface: (CANativeSurface) surface destroySurface: (BOOL) destroyWlSurface {
    if (surface.kind != CANativeSurfaceKindWayland || surface.surface == NULL)
        return;
    WaylandMetalSurface *metal = nil;
    @synchronized(self) {
        for (WaylandMetalSurface *candidate in _ownedMetalSurfaces) {
            if (candidate->surface == surface.surface) {
                metal = [candidate retain];
                break;
            }
        }
        if (metal != nil) {
            if (destroyWlSurface)
                [_ownedMetalSurfaces removeObjectIdenticalTo: metal];
            if ([_metalSurfaces count] > 0) {
                for (CAMetalLayer *layer in [[_metalSurfaces keyEnumerator] allObjects]) {
                    if ([_metalSurfaces objectForKey: layer] == metal)
                        [_metalSurfaces removeObjectForKey: layer];
                }
            }
            metal->layer = nil;
        }
    }
    if (metal == nil)
        return;
    if (metal->viewport) {
        request(metal->viewport, WP_VIEWPORT_DESTROY, WL_MARSHAL_FLAG_DESTROY);
        metal->viewport = NULL;
    }
    if (metal->subsurface) {
        request(metal->subsurface, WP_SUBSURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
        metal->subsurface = NULL;
    }
    if (destroyWlSurface && metal->surface) {
        request(metal->surface, WP_SURFACE_DESTROY, WL_MARSHAL_FLAG_DESTROY);
        metal->surface = NULL;
    }
    if (![_parent isInvalidated]) {
        struct wl_proxy *parentSurface = [_parent ensureSurface];
        if (parentSurface)
            [_parent commitParentSurface: parentSurface];
    }
    [[_parent waylandDisplay] flush];
    [metal release];
}

- (void) detachMetalSurface: (CANativeSurface) surface {
    [self releaseMetalSurface: surface destroySurface: NO];
}

- (void) detachMetalSurfaceForLayer: (CAMetalLayer *) layer {
    CANativeSurface surface = {};
    @synchronized(self) {
        WaylandMetalSurface *metal = [_metalSurfaces objectForKey: layer];
        if (metal == nil || metal->surface == NULL)
            return;
        surface.kind = CANativeSurfaceKindWayland;
        surface.surface = metal->surface;
    }
    [self releaseMetalSurface: surface destroySurface: NO];
}

- (void) destroyMetalSurface: (CANativeSurface) surface {
    [self releaseMetalSurface: surface destroySurface: YES];
}

@end
