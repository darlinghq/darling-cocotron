// Shared geometry for wp_fractional_scale_v1 (scale units are 1/120).
#ifndef WAYLAND_SCALE_H
#define WAYLAND_SCALE_H
#include <stdint.h>
#include <math.h>
#include <limits.h>

// The scale windows render at. NSScreen and NSWindow report whole scale
// factors, so a fractional preference is rounded up to the next whole scale:
// the buffer is drawn at that scale and presented at the logical size through
// the viewport, and the compositor scales it down.
static inline uint32_t WaylandIntegralScale120(uint32_t scale120) {
    uint64_t whole = ((uint64_t)scale120 + 119) / 120;
    if (whole == 0) whole = 1;
    return (uint32_t)(whole * 120);
}

// Round whole integral logical extents once, halfway away from zero. The limit
// belongs to the caller (drawable and SHM allocation limits can differ).
static inline int WaylandScaleExtent(int32_t logical, uint32_t scale120,
                                     int32_t limit, int32_t *pixels) {
    if (!pixels || logical <= 0 || !scale120 || limit <= 0) return 0;
    uint64_t value = ((uint64_t)logical * scale120 + 60) / 120;
    if (!value) value = 1;
    if (value > (uint32_t)limit) return 0;
    *pixels = (int32_t)value;
    return 1;
}

// A fractional surface uses wire buffer_scale=1: viewport source coordinates
// are buffer pixels. Quantize both logical crop endpoints against the actual
// rounded allocation; never separately round a crop width past the buffer.
static inline int WaylandScaleCrop(int32_t logical, int32_t pixels,
                                   int32_t start, int32_t end,
                                   int32_t *offset256, int32_t *extent256) {
    if (!offset256 || !extent256 || logical <= 0 || pixels <= 0 ||
        pixels > INT32_MAX / 256 || start < 0 || end <= start || end > logical)
        return 0;
    uint64_t left = ((uint64_t)start * pixels * 256 + logical / 2) / logical;
    uint64_t right = ((uint64_t)end * pixels * 256 + logical / 2) / logical;
    if (right <= left) return 0;
    *offset256 = (int32_t)left;
    *extent256 = (int32_t)(right - left);
    return 1;
}

// The part [start, start + length) of a picture of `logical` points that shows the buffer pixels
// [source256, source256 + extent256), in the same units of 1/256 pixel.
static inline int WaylandScalePart(int32_t source256, int32_t extent256, int32_t logical, int32_t start,
                                   int32_t length, int32_t *partSource256, int32_t *partExtent256) {
    if (logical <= 0 || start < 0 || length <= 0 || length > logical - start) return 0;
    int64_t left = (int64_t)extent256 * start / logical, right = (int64_t)extent256 * (start + (int64_t)length) / logical;
    if (right <= left) return 0;
    *partSource256 = (int32_t)(source256 + left);
    *partExtent256 = (int32_t)(right - left);
    return 1;
}

// A cursor surface carries its scale only in wl_surface.buffer_scale, which is
// an integer: round the preferred scale up to a whole one (scale units 1/120).
static inline uint32_t WaylandCursorBufferScale120(uint32_t scale120) {
    if (!scale120) return 120;
    uint64_t whole = ((uint64_t)scale120 + 119) / 120;
    return whole > UINT32_MAX / 120 ? 120 : (uint32_t)(whole * 120);
}
// The scale to tag a cursor image of width x height with, at most `scale`: the largest
// whole one that divides both sizes. A buffer that is not a multiple of buffer_scale is an
// invalid_size protocol error, which some compositors answer by disconnecting the client
// (a theme with no image of the requested size returns its nearest one, e.g. 64 for 72).
static inline int32_t WaylandCursorWireScale(int32_t width, int32_t height, int32_t scale) {
    if (width < 1 || height < 1) return 1;
    for (int32_t k = scale; k > 1; k--)
        if (width % k == 0 && height % k == 0) return k;
    return 1;
}

// Tracks the minimum EGL swapchain backbuffer dimensions and committed wp_viewport
// crop so unsetViewportSource(-1) is only armed across resizes while a smaller
// pre-resize backbuffer can still swap, rather than on every steady-state frame.
typedef struct WaylandSwapchainViewportTracker {
    int32_t targetWidth, targetHeight;
    int32_t minWidth, minHeight;
    uint8_t stableSwaps;
    uint8_t sourceUnsetPending;
    uint8_t hasCommittedViewport;
    int32_t committedSrcX, committedSrcY, committedSrcW, committedSrcH;
    int32_t committedDestW, committedDestH;
    int32_t committedMaxX, committedMaxY;
} WaylandSwapchainViewportTracker;

static inline void WaylandViewportTrackerInit(WaylandSwapchainViewportTracker *t,
                                              int32_t initialW, int32_t initialH) {
    *t = (WaylandSwapchainViewportTracker){
        .targetWidth = initialW,
        .targetHeight = initialH,
        .minWidth = initialW,
        .minHeight = initialH,
    };
}

static inline int32_t WaylandViewportTrackerFixedCeil64(int64_t fixed) {
    if (fixed <= 0) return 0;
    int64_t pixels = (fixed + 255) >> 8;
    return pixels > INT32_MAX ? INT32_MAX : (int32_t)pixels;
}

static inline int WaylandViewportTrackerNeedsUnset(const WaylandSwapchainViewportTracker *t) {
    return t->hasCommittedViewport &&
        (t->committedMaxX > t->minWidth || t->committedMaxY > t->minHeight);
}

static inline int WaylandViewportTrackerOnResize(WaylandSwapchainViewportTracker *t,
                                                 int32_t width, int32_t height) {
    if (width != t->targetWidth || height != t->targetHeight) {
        t->targetWidth = width;
        t->targetHeight = height;
        t->stableSwaps = 0;
    }
    if (t->minWidth == 0 || width < t->minWidth) t->minWidth = width;
    if (t->minHeight == 0 || height < t->minHeight) t->minHeight = height;
    return !t->sourceUnsetPending && WaylandViewportTrackerNeedsUnset(t);
}

static inline void WaylandViewportTrackerOnFlush(
    WaylandSwapchainViewportTracker *t, int32_t attachedW, int32_t attachedH,
    int32_t srcX, int32_t srcY, int32_t srcW, int32_t srcH,
    int32_t destW, int32_t destH, int surfaceStatePending,
    int *needsViewportCommit, int *needsTrailingUnset) {
    if (t->minWidth == 0 || attachedW < t->minWidth) t->minWidth = attachedW;
    if (t->minHeight == 0 || attachedH < t->minHeight) t->minHeight = attachedH;
    if (attachedW == t->targetWidth && attachedH == t->targetHeight) {
        if (t->stableSwaps < 4) t->stableSwaps++;
        if (t->stableSwaps >= 4) {
            t->minWidth = attachedW;
            t->minHeight = attachedH;
        }
    } else {
        t->stableSwaps = 0;
    }
    int sameGeom = t->hasCommittedViewport &&
        t->committedSrcX == srcX && t->committedSrcY == srcY &&
        t->committedSrcW == srcW && t->committedSrcH == srcH &&
        t->committedDestW == destW && t->committedDestH == destH;
    *needsViewportCommit = t->sourceUnsetPending || !sameGeom || surfaceStatePending;
    t->sourceUnsetPending = 0;
    t->hasCommittedViewport = 1;
    t->committedSrcX = srcX;
    t->committedSrcY = srcY;
    t->committedSrcW = srcW;
    t->committedSrcH = srcH;
    t->committedDestW = destW;
    t->committedDestH = destH;
    t->committedMaxX = WaylandViewportTrackerFixedCeil64((int64_t)srcX + (int64_t)srcW);
    t->committedMaxY = WaylandViewportTrackerFixedCeil64((int64_t)srcY + (int64_t)srcH);
    *needsTrailingUnset = WaylandViewportTrackerNeedsUnset(t);
}

// Whether a crop (in 1/256 pixel) lies inside every buffer that can still be swapped.
static inline int WaylandViewportTrackerFits(const WaylandSwapchainViewportTracker *t,
                                             int32_t srcX, int32_t srcY, int32_t srcW, int32_t srcH) {
    return WaylandViewportTrackerFixedCeil64((int64_t)srcX + srcW) <= t->minWidth &&
        WaylandViewportTrackerFixedCeil64((int64_t)srcY + srcH) <= t->minHeight;
}

static inline void WaylandViewportTrackerMarkUnset(WaylandSwapchainViewportTracker *t) {
    t->sourceUnsetPending = 1;
}
#endif
