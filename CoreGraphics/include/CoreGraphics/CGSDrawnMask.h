/*
 This file is part of Darling.

 Copyright (C) 2026 Darling contributors
*/

// Where a window takes the mouse because it draws something there.
//
// QUIRK: a press on a part of a window that is transparent goes to what is below the window. This holds for a window that
// is not opaque (-[NSWindow isOpaque]) and was never sent -setIgnoresMouseEvents:. After that call with NO the whole
// window takes the press, after YES nothing of it does. A part is transparent when the alpha of its pixels is zero in the
// backing: anything that is drawn, however faint, takes the press.
// Not documented as a rule. Evidence: black-box observation on macOS 27.3 and Mac OS X 10.14.4 (tier 2) with
// +[NSWindow windowNumberAtPoint:belowWindowWithWindowNumber:], the same on both: a view that draws an alpha of 0 or
// 0.001 (which is 0 in the backing) is passed over, one that draws 0.004 or more is found. The AppKit release notes for
// Mac OS X 10.3 say that -setIgnoresMouseEvents: "also works for transparent windows that want to receive mouse events".
// Observed there too and not followed here: an opaque window that draws nothing is passed over as well, and so is a window
// with a very low -alphaValue (0.02; 0.05 takes the press).
// What layers draw is taken by the same rule. That is an inference: only a view that draws was observed.
// On X11 a titled window takes the mouse everywhere, as the window manager's frame around it does. Without a compositing
// manager there, what a clear window does not draw itself is cut out of it, and -setIgnoresMouseEvents: does not bring it back.
// Tests: tests/appkit-window-transparent-part-mouse.m (Wayland), tests/appkit-window-mouse-where-drawn-x11.m
#ifndef CGSDRAWNMASK_H
#define CGSDRAWNMASK_H

#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// The least alpha byte that takes the mouse.
#define kCGSDrawnAlphaByte 1
// The masks have a byte for a square of about this many points: 255 when any pixel in it takes the mouse, else 0. The top
// row is first. So the edge of what takes the mouse is up to this much outside of what is drawn, and never inside.
#define kCGSDrawnCellPoints 4
// A region has at most this many rectangles; a mask that needs more is made coarser.
enum { kCGSDrawnRectsMax = 256 };

// How long the next mask of a window waits after one that took this many seconds of its thread. That thread spends at most a
// 60th of its time on them. A renderer without a GPU has other threads that do more of the work, which is why it is not
// more. One slow mask between fast ones, like the first, does not count.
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

// Whether nothing at all is drawn in a part of a backing, which is most of a clear window.
static inline bool CGSDrawnMaskNothing(const uint8_t *bytes, size_t rowBytes, size_t width, size_t height) {
    const uint8_t alphaBytes[4] = {0, 0, 0, 255};
    uint32_t alpha;
    memcpy(&alpha, alphaBytes, 4);
    for (; height > 0; height--, bytes += rowBytes) {
        uint32_t any = 0, pixel;
        for (size_t i = 0; i < width; i++) {
            memcpy(&pixel, bytes + i * 4, 4);
            any |= pixel;
        }
        if (any & alpha)
            return false;
    }
    return true;
}

// Brings the bytes of a mask up to date with a part of a backing, whose pixels have 4 bytes with the alpha last. The sizes and
// the edges of the part are in pixels; the mask has a byte for each square of `cell` pixels, also of one that is cut off at
// the right or at the bottom.
static inline void CGSDrawnMaskReduce(const uint8_t *bytes, size_t rowBytes, size_t pixelsWide, size_t pixelsHigh, size_t cell,
                                      size_t left, size_t top, size_t right, size_t bottom, uint8_t *mask) {
    const size_t width = (pixelsWide + cell - 1) / cell, height = (pixelsHigh + cell - 1) / cell;
    left /= cell;
    top /= cell;
    right = (right + cell - 1) / cell < width ? (right + cell - 1) / cell : width;
    bottom = (bottom + cell - 1) / cell < height ? (bottom + cell - 1) / cell : height;
    for (size_t y = top; y < bottom; y++) {
        const uint8_t *rows = bytes + y * cell * rowBytes;
        const size_t rowCount = pixelsHigh - y * cell < cell ? pixelsHigh - y * cell : cell;
        for (size_t x = left; x < right; x++) {
            // A look at 16 cells at once
            const size_t next = x + 16 < right ? x + 16 : right;
            const size_t end = next * cell < pixelsWide ? next * cell : pixelsWide;
            if ((x - left) % 16 == 0 && CGSDrawnMaskNothing(rows + x * cell * 4, rowBytes, end - x * cell, rowCount)) {
                memset(mask + y * width + x, 0, next - x);
                x = next - 1;
                continue;
            }
            const size_t pixels = pixelsWide - x * cell < cell ? pixelsWide - x * cell : cell;
            uint8_t drawn = 0;
            for (size_t row = 0; row < rowCount && !drawn; row++) {
                const uint8_t *alpha = rows + row * rowBytes + x * cell * 4 + 3;
                for (size_t i = 0; i < pixels; i++)
                    drawn |= alpha[i * 4] >= kCGSDrawnAlphaByte;
            }
            mask[y * width + x] = drawn ? 255 : 0;
        }
    }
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
