/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the unit conversions.

// The values come from plans/gui-backend-contract.md sections 2 (the worked example at scale 2), 5 (window size budget)
// and 7, worked by hand there, not from the code.

#include <math.h>
#include <string.h>

#include "CGSMacOSGeom.h"
#include "check.h"

int main(void) {
    // A 256 x 192 point window, Cocoa frame {100, 300, 256, 192}, main display 1440 x 900 points at scale 200.
    cgs_rect frame = {100, 300, 256, 192};
    dh_window_desc d;
    CHECK(cgs_px_ceil(256, 200) == 512 && cgs_px_ceil(192, 200) == 384);
    CHECK(cgs_px_ceil(256, 100) == 256);
    CHECK(cgs_px_ceil(100.2, 100) == 101); // rounded up
    CHECK(cgs_max_dim(256, 512) == 1024 && cgs_max_dim(192, 384) == 768);
    CHECK(cgs_max_dim(1440, 2880) == DH_WINDOW_MAX_DIM && cgs_max_dim(900, 1800) == 3600);
    CHECK(cgs_max_dim(100, 300) == 400);                 // points at 400 percent, above the pixels
    CHECK(cgs_max_dim(2000, DH_WINDOW_MAX_DIM + 1) == 0); // cannot be made
    CHECK(cgs_max_dim(10, 50) == 50);                    // never below the pixels

    cgs_frame_to_host(frame, 900, 200, &d);
    CHECK(d.x == 100 && d.y == 408 && d.w == 512 && d.h == 384 && d.scale_pct == 200);

    // The click at host pixel (80, 304): local (40, 152) points, global (140, 560); AppKit then has Cocoa y 340 and the
    // base point (40, 40).
    double gx, gy;
    cgs_host_to_global(80, 304, 200, frame, 900, &gx, &gy);
    CHECK_NEAR(gx, 140);
    CHECK_NEAR(gy, 560);
    CHECK_NEAR(900 - gy - frame.y, 40);
    CHECK_NEAR(gx - frame.x, 40);
    cgs_host_to_global(40, 152, 100, frame, 900, &gx, &gy); // the same point at scale 1
    CHECK_NEAR(gx, 140);
    CHECK_NEAR(gy, 560);

    // The inset rectangle of P3 (x 16..80, y 24..56 in the window base) at scale 2 in the 512 x 384 backing: x 32..160,
    // y 272..336 from the top, one pixel of margin.
    dh_rect r;
    CHECK(cgs_dirty_to_damage((cgs_rect){16, 24, 64, 32}, 200, 512, 384, &r));
    CHECK(r.x == 31 && r.y == 271 && r.w == 130 && r.h == 66);
    CHECK(cgs_dirty_to_damage((cgs_rect){16, 24, 64, 32}, 100, 256, 192, &r));
    CHECK(r.x == 15 && r.y == 135 && r.w == 66 && r.h == 34);
    CHECK(!cgs_dirty_to_damage((cgs_rect){1000, 1000, 5, 5}, 100, 256, 192, &r)); // outside the backing

    // Damage as -presentBackingBytes: is given it, in pixels.
    CHECK(cgs_damage_clip((cgs_rect){10.2, 5.5, 3, 3}, 100, 100, &r) == CGS_DAMAGE_RECT);
    CHECK(r.x == 10 && r.y == 5 && r.w == 4 && r.h == 4);
    CHECK(cgs_damage_clip((cgs_rect){-5, -5, 20, 20}, 100, 100, &r) == CGS_DAMAGE_RECT);
    CHECK(r.x == 0 && r.y == 0 && r.w == 15 && r.h == 15);
    CHECK(cgs_damage_clip((cgs_rect){90, 90, 20, 20}, 100, 100, &r) == CGS_DAMAGE_RECT);
    CHECK(r.x == 90 && r.y == 90 && r.w == 10 && r.h == 10);
    CHECK(cgs_damage_clip((cgs_rect){200, 0, 5, 5}, 100, 100, &r) == CGS_DAMAGE_EMPTY);
    CHECK(cgs_damage_clip((cgs_rect){0, 0, 0, 0}, 100, 100, &r) == CGS_DAMAGE_EMPTY);
    CHECK(cgs_damage_clip((cgs_rect){NAN, 0, 5, 5}, 100, 100, &r) == CGS_DAMAGE_FULL);
    CHECK(cgs_damage_clip((cgs_rect){0, 0, INFINITY, 5}, 100, 100, &r) == CGS_DAMAGE_FULL);
    r = cgs_rect_union((dh_rect){0, 0, 10, 10}, (dh_rect){5, 5, 10, 10});
    CHECK(r.x == 0 && r.y == 0 && r.w == 15 && r.h == 15);
    r = cgs_rect_union((dh_rect){5, 5, 10, 10}, (dh_rect){0, 0, 10, 10});
    CHECK(r.x == 0 && r.y == 0 && r.w == 15 && r.h == 15);

    CHECK(!cgs_scale_pct_valid(0) && !cgs_scale_pct_valid(49) && cgs_scale_pct_valid(50) && cgs_scale_pct_valid(400) &&
          !cgs_scale_pct_valid(401));
    CHECK(cgs_scale_pct_from_120(120) == 100 && cgs_scale_pct_from_120(240) == 200 && cgs_scale_pct_from_120(180) == 150 &&
          cgs_scale_pct_from_120(130) == 108 && cgs_scale_pct_from_120(170) == 142);
    CHECK(cgs_backing_scale(100) == 1 && cgs_backing_scale(150) == 2 && cgs_backing_scale(200) == 2 &&
          cgs_backing_scale(201) == 3 && cgs_backing_scale(50) == 1);

    // The title: at most 512 bytes, cut at a code point boundary.
    char title[600];
    memset(title, 'a', sizeof title);
    CHECK(cgs_utf8_cut(title, 600, 512) == 512 && cgs_utf8_cut(title, 100, 512) == 100);
    title[511] = (char) 0xC3; // a two byte character that ends at byte 513
    title[512] = (char) 0xA9;
    CHECK(cgs_utf8_cut(title, 513, 512) == 511);
    CHECK_DONE();
}
