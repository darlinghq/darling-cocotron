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

#include "MacOSGeometry.h"

#include <math.h>

// Products of whole numbers that are exact in a double can come out a hair above the whole number.
#define EPSILON 1e-9

int mab_backing_extent(double w, double h, uint32_t scale_pct, uint32_t *px_w, uint32_t *px_h) {
    if (!isfinite(w) || !isfinite(h) || scale_pct < MAB_SCALE_PCT_MIN || scale_pct > MAB_SCALE_PCT_MAX)
        return 0;
    double pw = ceil(w * scale_pct / 100.0 - EPSILON), ph = ceil(h * scale_pct / 100.0 - EPSILON);
    if (!(pw >= 1))
        pw = 1;
    if (!(ph >= 1))
        ph = 1;
    if (pw > MAB_MAX_DIM || ph > MAB_MAX_DIM)
        return 0;
    *px_w = (uint32_t) pw;
    *px_h = (uint32_t) ph;
    return 1;
}

uint32_t mab_scale120(uint32_t scale_pct) {
    return (uint32_t) (((uint64_t) scale_pct * 120 + 50) / 100);
}

uint32_t mab_scale_pct(double factor) {
    return (uint32_t) lround(factor * 100.0);
}

mab_transform mab_user_to_device(uint32_t scale_pct, uint32_t backing_h) {
    double s = scale_pct / 100.0;
    mab_transform t = {s, 0, 0, -s, 0, backing_h};
    return t;
}

void mab_global_to_base(double gx, double gy, mab_rect frame, double main_max_y, double *bx, double *by) {
    *bx = gx - frame.x;
    *by = (main_max_y - gy) - frame.y;
}

void mab_damage_reset(mab_damage *damage) {
    *damage = (mab_damage){.full = 1};
}

void mab_damage_mark_full(mab_damage *damage) {
    damage->full = 1;
}

void mab_damage_add(mab_damage *damage, mab_rect dirty, uint32_t scale_pct, uint32_t backing_w, uint32_t backing_h) {
    if (!isfinite(dirty.x) || !isfinite(dirty.y) || !isfinite(dirty.w) || !isfinite(dirty.h) || backing_w == 0 ||
        backing_h == 0 || scale_pct == 0) {
        damage->full = 1;
        return;
    }
    if (dirty.w <= 0 || dirty.h <= 0)
        return;
    double s = scale_pct / 100.0;
    double x0 = floor(dirty.x * s) - 1, x1 = ceil((dirty.x + dirty.w) * s) + 1;
    // The base space has y up; the backing has row 0 on top.
    double y0 = floor(backing_h - (dirty.y + dirty.h) * s) - 1, y1 = ceil(backing_h - dirty.y * s) + 1;
    if (x0 < 0)
        x0 = 0;
    if (y0 < 0)
        y0 = 0;
    if (x1 > backing_w)
        x1 = backing_w;
    if (y1 > backing_h)
        y1 = backing_h;
    if (!(x1 > x0) || !(y1 > y0))
        return;
    if (!damage->has_rect) {
        damage->x0 = x0, damage->y0 = y0, damage->x1 = x1, damage->y1 = y1;
        damage->has_rect = 1;
        return;
    }
    if (x0 < damage->x0)
        damage->x0 = x0;
    if (y0 < damage->y0)
        damage->y0 = y0;
    if (x1 > damage->x1)
        damage->x1 = x1;
    if (y1 > damage->y1)
        damage->y1 = y1;
}

int mab_damage_pending(const mab_damage *damage) {
    return damage->full || damage->has_rect;
}

mab_rect mab_damage_take(mab_damage *damage, uint32_t backing_w, uint32_t backing_h) {
    mab_rect rect = {0, 0, backing_w, backing_h};
    if (!damage->full && damage->has_rect) {
        rect.x = damage->x0, rect.y = damage->y0;
        rect.w = damage->x1 - damage->x0, rect.h = damage->y1 - damage->y0;
    }
    damage->full = 0;
    damage->has_rect = 0;
    return rect;
}
