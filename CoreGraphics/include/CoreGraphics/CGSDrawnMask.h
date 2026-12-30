/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors
*/

// Where a window takes the mouse because it draws something there.
//
// QUIRK: a press on a part of a window that is transparent goes to what is below the window. This holds for a window that
// is not opaque (-[NSWindow isOpaque]) and was never sent -setIgnoresMouseEvents:. After that call with NO the whole
// window takes the press, after YES nothing of it does.
// Evidence, none of it a statement of the rule by Apple:
// - the AppKit release notes for Mac OS X 10.3 say that -setIgnoresMouseEvents: now "also works for transparent windows
//   that want to receive mouse events" (tier 1),
//   https://developer.apple.com/library/archive/releasenotes/AppKit/RN-AppKitOlderNotes/index.html
// - K. Thomases on cocoa-dev, 2012-02-01, "Transparent window not getting mouse down events", names the three states; the
//   program that was asked about got the presses from a background with an alpha of 0.05 on (tier 4),
// - https://github.com/loomhq/ElectronMacOSClickThrough describes the same three states (tier 4).
// - two threads in Apple's developer forums report it as a fault that a transparent part took the press (tier 4):
//   https://developer.apple.com/forums/thread/737584, on macOS 14 after repeated redraws, not on 13, and
//   https://developer.apple.com/forums/thread/814798, on the release candidate of macOS 26.3, not on any version
//   before; repaired in 26.3 according to two posts, and back in a beta of 26.4 according to a third, at second hand,
// - https://github.com/kerwincarpede/nimble/issues/676 asked +[NSWindow windowNumberAtPoint:belowWindowWithWindowNumber:]
//   about a clear panel that was never sent -setIgnoresMouseEvents: (tier 4, macOS version not given). With an empty view in
//   it the panel was passed over.
// Not covered: with an empty transparent WKWebView in it, the same panel was found, although nothing is drawn there. The
// rule here has no case for that.
// The limit is that 0.05: the only value with an observation. What macOS does between 0 and 0.05 is not known.
// Test: tests/appkit-window-transparent-part-mouse.m
#ifndef CGSDRAWNMASK_H
#define CGSDRAWNMASK_H

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// The least alpha that takes the mouse.
#define kCGSDrawnAlpha 0.05
// The masks have a byte for a square of about this many points: 255 when any pixel in it takes the mouse, else 0. The top
// row is first. So the edge of what takes the mouse is up to this much outside of what is drawn, and never inside.
#define kCGSDrawnCellPoints 4
// A region has at most this many rectangles; a mask that needs more is made coarser.
enum { kCGSDrawnRectsMax = 256 };

// How long the next mask of a window waits after one that took this many seconds of its thread. That thread spends at most a
// 60th of its time on them. One slow mask between fast ones, like the first, does not count.
static inline double CGSDrawnMaskPause(double took, double *tookBefore) {
    double least = fmin(took, *tookBefore);
    *tookBefore = took;
    return fmin(least * 60, 0.1);
}

// Points, y down.
typedef struct {
    int32_t x, y, width, height;
} CGSDrawnRect;

static inline size_t CGSDrawnMaskSkip(const uint8_t *row, size_t x, size_t width, uint8_t value) {
    const uint64_t eight = value ? ~(uint64_t) 0 : 0;
    uint64_t cells;
    while (x + 8 <= width && (memcpy(&cells, row + x, 8), cells == eight))
        x += 8;
    while (x < width && row[x] == value)
        x++;
    return x;
}

// Returns more than kCGSDrawnRectsMax when they do not fit.
static inline size_t CGSDrawnMaskOutline(const uint8_t *mask, size_t width, size_t height, double cell, CGSDrawnRect *rects) {
    size_t used = 0;
    for (size_t y = 0, end; y < height; y = end) {
        const uint8_t *row = mask + y * width;
        for (end = y + 1; end < height && memcmp(row, mask + end * width, width) == 0;)
            end++;
        int32_t top = (int32_t) floor(y * cell), bottom = (int32_t) ceil(end * cell);
        for (size_t x = CGSDrawnMaskSkip(row, 0, width, 0), start; x < width; x = CGSDrawnMaskSkip(row, x, width, 0)) {
            start = x;
            x = CGSDrawnMaskSkip(row, x, width, 255);
            if (used == kCGSDrawnRectsMax)
                return used + 1;
            int32_t left = (int32_t) floor(start * cell);
            rects[used++] = (CGSDrawnRect) {left, top, (int32_t) ceil(x * cell) - left, bottom - top};
        }
    }
    return used;
}

// The rectangles of a mask with cells of `cell` points, malloc'd for kCGSDrawnRectsMax of them. They can overlap.
static inline CGSDrawnRect *CGSDrawnMaskCopyRects(const uint8_t *mask, size_t width, size_t height, double cell, size_t *count) {
    CGSDrawnRect *rects = malloc(kCGSDrawnRectsMax * sizeof(*rects));
    uint8_t *coarse = NULL;
    while ((*count = CGSDrawnMaskOutline(mask, width, height, cell, rects)) > kCGSDrawnRectsMax) {
        size_t halfWidth = (width + 1) / 2, halfHeight = (height + 1) / 2;
        uint8_t *half = calloc(halfWidth, halfHeight);
        for (size_t y = 0; y < height; y++)
            for (size_t x = 0; x < width; x++)
                half[y / 2 * halfWidth + x / 2] |= mask[y * width + x];
        free(coarse);
        mask = coarse = half;
        width = halfWidth;
        height = halfHeight;
        cell *= 2;
    }
    free(coarse);
    return rects;
}

#endif
