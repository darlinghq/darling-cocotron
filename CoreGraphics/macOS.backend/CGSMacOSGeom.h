/* CoreGraphics macOS backend: unit conversions between the guest's spaces and the host's.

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

// Plain C, no Objective-C and no CoreFoundation, so that the arithmetic can be tested as a host program. The spaces
// are those of plans/gui-backend-contract.md section 2: Cocoa global (bottom left of the main display, y up, points),
// CG global (top left, y down, points) and host pixels (top left, at the scale_pct the guest was last told).

#ifndef CGSMACOSGEOM_H
#define CGSMACOSGEOM_H

#include <stdint.h>

#include "darlinghost.h"

// The largest window edge in pixels. darlinghost.h is to define it (the limit is expected to grow); until it does the
// backend has this one definition and uses the name everywhere else.
#ifndef DH_WINDOW_MAX_DIM
#define DH_WINDOW_MAX_DIM 4096u
#endif

#define CGS_SCALE_PCT_MIN 50u
#define CGS_SCALE_PCT_MAX 400u

typedef struct cgs_rect {
    double x, y, w, h;
} cgs_rect;

int cgs_scale_pct_valid(uint32_t scale_pct);
// The scale_pct of a scale in 1/120 (presentedBackingScale), rounded.
uint32_t cgs_scale_pct_from_120(uint32_t scale120);
// Whole device pixels per point, at least 1: what a CGSScreen reports.
uint32_t cgs_backing_scale(uint32_t scale_pct);

// A size in points as pixels at the scale, rounded up.
uint32_t cgs_px_ceil(double points, uint32_t scale_pct);
// max_w or max_h of a window: its size in points at the top scale, no less than its pixels, no more than
// DH_WINDOW_MAX_DIM. 0 when the pixels alone are above the limit (the window cannot be made).
uint32_t cgs_max_dim(double points, uint32_t px);

// The FRAME descriptor for a frame in Cocoa global space: x and y are global points, top left, y down; w and h pixels.
void cgs_frame_to_host(cgs_rect frame, double main_max_y, uint32_t scale_pct, dh_window_desc *d);
// A host pixel position inside a window whose Cocoa frame is given, as a CG global point.
void cgs_host_to_global(int32_t px, int32_t py, uint32_t scale_pct, cgs_rect frame, double main_max_y, double *gx,
                        double *gy);

// What a present sends for the damage of a flush (pixels from the top left, as -presentBackingBytes: is given it).
// FULL: not finite, so present everything; EMPTY: nothing changed, make no call; RECT: *out is the rectangle.
typedef enum { CGS_DAMAGE_FULL, CGS_DAMAGE_EMPTY, CGS_DAMAGE_RECT } cgs_damage_kind;
cgs_damage_kind cgs_damage_clip(cgs_rect damage, uint32_t backing_w, uint32_t backing_h, dh_rect *out);
// What a frame of a window needs. OK: it fits the maximum the window was made with. RECREATE: it does not, and
// allow_recreate is nonzero so the window is made again with maxima in max_w and max_h (each at least the previous
// maximum and at most DH_WINDOW_MAX_DIM). CLAMP: it does not, and allow_recreate is zero or it cannot be made larger:
// w and h are the clamped pixel size. w and h are the pixel size at scale_pct otherwise.
typedef enum { CGS_FIT_OK, CGS_FIT_RECREATE, CGS_FIT_CLAMP } cgs_fit_kind;
typedef struct cgs_fit {
    cgs_fit_kind kind;
    uint32_t w, h, max_w, max_h;
} cgs_fit;
cgs_fit cgs_frame_fit(cgs_rect points, uint32_t scale_pct, uint32_t max_w, uint32_t max_h, int allow_recreate);

// The length of at most max bytes of the UTF-8 text that ends at a code point boundary.
uint32_t cgs_utf8_cut(const char *text, uint32_t length, uint32_t max);

#endif
