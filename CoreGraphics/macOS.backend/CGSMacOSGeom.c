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

#include "CGSMacOSGeom.h"

#include <math.h>

// Products of whole numbers that are exact in a double can come out a hair above the whole number.
#define EPSILON 1e-9

int cgs_scale_pct_valid(uint32_t scale_pct) {
    return scale_pct >= CGS_SCALE_PCT_MIN && scale_pct <= CGS_SCALE_PCT_MAX;
}

uint32_t cgs_scale_pct_from_120(uint32_t scale120) {
    return (uint32_t) (((uint64_t) scale120 * 100 + 60) / 120);
}

uint32_t cgs_backing_scale(uint32_t scale_pct) {
    uint32_t whole = (scale_pct + 99) / 100;
    return whole < 1 ? 1 : whole;
}

uint32_t cgs_px_ceil(double points, uint32_t scale_pct) {
    double px = ceil(points * scale_pct / 100.0 - EPSILON);
    if (!(px >= 1))
        return 1;
    return px > 4294967295.0 ? 4294967295u : (uint32_t) px;
}

uint32_t cgs_max_dim(double points, uint32_t px) {
    if (px > DH_WINDOW_MAX_DIM)
        return 0;
    double wanted = ceil(points * (CGS_SCALE_PCT_MAX / 100.0) - EPSILON);
    uint32_t max = wanted > DH_WINDOW_MAX_DIM ? DH_WINDOW_MAX_DIM : (wanted < 1 ? 1 : (uint32_t) wanted);
    return max < px ? px : max;
}

void cgs_frame_to_host(cgs_rect frame, double main_max_y, uint32_t scale_pct, dh_window_desc *d) {
    d->x = (int32_t) lround(frame.x);
    d->y = (int32_t) lround(main_max_y - frame.y - frame.h);
    d->w = cgs_px_ceil(frame.w, scale_pct);
    d->h = cgs_px_ceil(frame.h, scale_pct);
    d->scale_pct = scale_pct;
}

void cgs_host_to_global(int32_t px, int32_t py, uint32_t scale_pct, cgs_rect frame, double main_max_y, double *gx,
                        double *gy) {
    double local_x = px * 100.0 / scale_pct, local_y = py * 100.0 / scale_pct;
    *gx = frame.x + local_x;
    *gy = (main_max_y - frame.y - frame.h) + local_y;
}

static int clip(double x0, double y0, double x1, double y1, uint32_t bw, uint32_t bh, dh_rect *out) {
    if (x0 < 0)
        x0 = 0;
    if (y0 < 0)
        y0 = 0;
    if (x1 > bw)
        x1 = bw;
    if (y1 > bh)
        y1 = bh;
    if (!(x1 > x0) || !(y1 > y0))
        return 0;
    out->x = (int32_t) x0;
    out->y = (int32_t) y0;
    out->w = (int32_t) (x1 - x0);
    out->h = (int32_t) (y1 - y0);
    return 1;
}

cgs_damage_kind cgs_damage_clip(cgs_rect damage, uint32_t backing_w, uint32_t backing_h, dh_rect *out) {
    if (!isfinite(damage.x) || !isfinite(damage.y) || !isfinite(damage.w) || !isfinite(damage.h))
        return CGS_DAMAGE_FULL;
    return clip(floor(damage.x), floor(damage.y), ceil(damage.x + damage.w), ceil(damage.y + damage.h), backing_w,
                backing_h, out)
                   ? CGS_DAMAGE_RECT
                   : CGS_DAMAGE_EMPTY;
}

cgs_fit cgs_frame_fit(cgs_rect points, uint32_t scale_pct, uint32_t max_w, uint32_t max_h, int allow_recreate) {
    cgs_fit fit = {CGS_FIT_OK, cgs_px_ceil(points.w, scale_pct), cgs_px_ceil(points.h, scale_pct), max_w, max_h};
    if (fit.w <= max_w && fit.h <= max_h)
        return fit;
    uint32_t new_w = cgs_max_dim(points.w, fit.w), new_h = cgs_max_dim(points.h, fit.h);
    if (allow_recreate && new_w != 0 && new_h != 0) {
        fit.kind = CGS_FIT_RECREATE;
        fit.max_w = new_w > max_w ? new_w : max_w;
        fit.max_h = new_h > max_h ? new_h : max_h;
        return fit;
    }
    fit.kind = CGS_FIT_CLAMP;
    fit.w = fit.w < max_w ? fit.w : max_w;
    fit.h = fit.h < max_h ? fit.h : max_h;
    return fit;
}

uint32_t cgs_utf8_cut(const char *text, uint32_t length, uint32_t max) {
    if (length <= max)
        return length;
    while (max > 0 && (((unsigned char) text[max]) & 0xC0) == 0x80)
        max--;
    return max;
}
