/* AppKit macOS backend: the sums of a window's backing and damage.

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

// Plain C, no Objective-C and no CoreFoundation, so that it can be tested as a host program. The spaces are those of
// plans/gui-backend-contract.md section 2: window base (bottom left of the window, y up, points), Cocoa global (bottom
// left of the main display, y up), CG global (top left, y down) and backing pixels (top left, at scale_pct).

#ifndef MACOSGEOMETRY_H
#define MACOSGEOMETRY_H

#include <stdint.h>

// The largest edge of a host window in pixels (section 5). A backing above it could not be presented.
#define MAB_MAX_DIM 4096u

#define MAB_SCALE_PCT_MIN 50u
#define MAB_SCALE_PCT_MAX 400u

typedef struct mab_rect {
    double x, y, w, h;
} mab_rect;

// The pixel size of a window of w x h points at scale_pct, each edge rounded up, at least 1: the size of its backing.
// 0, and nothing written, when a value is not finite, scale_pct is out of range or an edge is above MAB_MAX_DIM.
int mab_backing_extent(double w, double h, uint32_t scale_pct, uint32_t *px_w, uint32_t *px_h);

// What the UI layer gives the window system for a backing: the scale in 1/120 (scale_pct * 120 / 100, rounded; the
// window system turns it back with round(scale120 * 100 / 120)).
uint32_t mab_scale120(uint32_t scale_pct);
// The scale_pct of a backing scale factor (the window system reports pct / 100.0), rounded.
uint32_t mab_scale_pct(double factor);

// The transform from user space (points, y up) to the pixels (y down) of a backing of px_w x px_h pixels that shows a
// window of w x h points. The scale is the pixels over the points of each axis: the backing is rounded up to whole
// pixels, so at 125 percent 101 points are 127 pixels and the drawing has to cover all of them.
typedef struct mab_transform {
    double a, b, c, d, tx, ty;
} mab_transform;
mab_transform mab_user_to_device(uint32_t px_w, uint32_t px_h, double w, double h);

// A point in CG global space (the pointer position: top left of the main display, y down) in the base space of a
// window whose frame is given in Cocoa global space.
void mab_global_to_base(double gx, double gy, mab_rect frame, double main_max_y, double *bx, double *by);

// What of a backing has to be given to the window system. A backing that is new, or whose pixels were handed out to be
// drawn anywhere, is presented whole; after that only what was dirtied.
typedef struct mab_damage {
    int full; // everything is to be presented
    int has_rect;
    double x0, y0, x1, y1; // the union of the dirty rectangles, in pixels from the top left
} mab_damage;

// A new backing: nothing presented yet.
void mab_damage_reset(mab_damage *damage);
void mab_damage_mark_full(mab_damage *damage);
// A rectangle of the window base (points) of a window of w x h points changed. It is converted to the pixels of the
// backing (the scale of each axis is the backing over the window, as in mab_user_to_device) with a margin of one pixel,
// cut to the backing, and joined to what is pending. A rectangle that is not finite makes the damage full; an empty one
// changes nothing.
void mab_damage_add(mab_damage *damage, mab_rect dirty, double w, double h, uint32_t backing_w, uint32_t backing_h);
// Whether a flush has something to present.
int mab_damage_pending(const mab_damage *damage);
// Whether showing the window is to flush: a present that failed (the host cannot take pixels of a window it does not show,
// or timed out) left all of the backing pending, and nothing else would present it.
int mab_show_needs_flush(const mab_damage *damage, int has_backing);
// The rectangle to present, in pixels: the whole backing unless only part is pending. What was pending is cleared, as
// the pixels are on their way; a present that fails marks the damage full again.
mab_rect mab_damage_take(mab_damage *damage, uint32_t backing_w, uint32_t backing_h);

// What a flush does when its present returns. A flush gives the host the pixels of the backing it had when it began, and
// the present can take long: the window may have a new backing by then (a new size, a new scale), which the host must not
// be left without. generation is a number that changes with every backing.
typedef enum {
    MAB_PRESENT_DONE, // the host has the pixels of the current backing
    MAB_PRESENT_KEEP, // the present failed: the next flush presents all of it again
    MAB_PRESENT_REDO  // the backing changed meanwhile: all of it is damaged, and a flush is scheduled
} mab_present_verdict;
mab_present_verdict mab_present_result(uint64_t generation_then, uint64_t generation_now, int presented);

// What the window does when the host reports its scale. announced_pct is what AppKit was last told, live_pct the scale
// now, context_pct the scale of the backing (0 when there is none). A scale that went to another value and came back
// leaves a backing made in between.
typedef enum {
    MAB_SCALE_KEEP,
    MAB_SCALE_REBUILD, // a new backing; AppKit was told nothing different
    MAB_SCALE_ANNOUNCE // a new backing, and AppKit is told the new scale
} mab_scale_action;
mab_scale_action mab_scale_update(uint32_t announced_pct, uint32_t live_pct, uint32_t context_pct);

// What to ask the host for when it made the window smaller than the window's minimum size (the host is not told the minimum:
// the protocol has no message for it). host_w x host_h is the size it reports, min_w x min_h the minimum, and last_w x last_h the
// size a correction was last asked for (0 x 0 for none). Returns 1 and the size to ask for (each edge at least the minimum) when
// the host's size is below the minimum in either edge and is not the size already corrected: a host that keeps a size it was
// asked to leave is asked once, so a refusal is not a loop. A size that holds returns 0.
int mab_min_size_correction(double host_w, double host_h, double min_w, double min_h, double last_w, double last_h,
                            double *want_w, double *want_h);

#endif
