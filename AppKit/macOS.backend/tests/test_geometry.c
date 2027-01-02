/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the backing, scale, transform, pointer and damage sums.

// The values come from plans/gui-backend-contract.md: section 2 (the worked example: a 256 x 192 point window, Cocoa frame
// {100, 300, 256, 192}, main display 900 points high; at scale 2 the backing is 512 x 384 and the click at pixel (80, 304)
// is the base point (40, 40); at scale 1 it is pixel (40, 152)), section 5 (edges up to 4096) and section 7 (the
// damage rule: points to pixels, y flipped against the backing, one pixel of margin, cut to the backing, one union). The
// damage rectangles are worked by hand from that rule.

#include <math.h>

#include "MacOSGeometry.h"
#include "check.h"

static void check_rect(mab_rect r, double x, double y, double w, double h) {
    CHECK_NEAR(r.x, x);
    CHECK_NEAR(r.y, y);
    CHECK_NEAR(r.w, w);
    CHECK_NEAR(r.h, h);
}

int main(void) {
    uint32_t w = 0, h = 0;

    // Backing sizes.
    CHECK(mab_backing_extent(256, 192, 200, &w, &h) && w == 512 && h == 384);
    CHECK(mab_backing_extent(256, 192, 100, &w, &h) && w == 256 && h == 192);
    CHECK(mab_backing_extent(100.2, 50, 100, &w, &h) && w == 101 && h == 50); // rounded up
    CHECK(mab_backing_extent(0, -5, 100, &w, &h) && w == 1 && h == 1);        // at least one pixel
    CHECK(mab_backing_extent(2048, 2048, 200, &w, &h) && w == 4096 && h == 4096);
    CHECK(!mab_backing_extent(2049, 100, 200, &w, &h)); // 4098 pixels: the host cannot show it
    CHECK(!mab_backing_extent(100, 2049, 200, &w, &h));
    CHECK(!mab_backing_extent(NAN, 10, 100, &w, &h) && !mab_backing_extent(10, INFINITY, 100, &w, &h));
    CHECK(!mab_backing_extent(10, 10, 0, &w, &h) && !mab_backing_extent(10, 10, 49, &w, &h) &&
          !mab_backing_extent(10, 10, 401, &w, &h));
    CHECK(mab_backing_extent(2048, 2048.5, 200, &w, &h) == 0 && mab_backing_extent(2048.5, 2048, 200, &w, &h) == 0); // 4097
    // 128.8 points at 125 percent are 161 pixels, which the product in a double (161.00000000000003) must not make 162.
    CHECK(mab_backing_extent(128.8, 10, 125, &w, &h) && w == 161 && h == 13);
    CHECK(mab_backing_extent(10, 128.8, 125, &w, &h) && w == 13 && h == 161);
    CHECK(mab_backing_extent(101, 101, 125, &w, &h) && w == 127 && h == 127);
    CHECK(mab_backing_extent(10, 10, 50, &w, &h) && w == 5 && h == 5);
    // The tolerance is far smaller than any fraction of a pixel a window can have.
    CHECK(mab_backing_extent(10.05, 10, 100, &w, &h) && w == 11 && h == 10);
    CHECK(mab_backing_extent(10, 10.05, 100, &w, &h) && w == 10 && h == 11);
    CHECK(mab_backing_extent(10.00005, 10, 100, &w, &h) && w == 11);
    CHECK(mab_backing_extent(10, 10.00005, 100, &w, &h) && h == 11);
    // A height of 0 is one pixel, whatever the width and the scale.
    CHECK(mab_backing_extent(100, 0, 200, &w, &h) && w == 200 && h == 1);
    CHECK(mab_backing_extent(0, 100, 200, &w, &h) && w == 1 && h == 200);
    CHECK(mab_backing_extent(10, 10, 400, &w, &h) && w == 40 && h == 40);
    w = 7;
    CHECK(!mab_backing_extent(NAN, 10, 100, &w, &h) && w == 7); // nothing written on failure

    // The scale given to the window system, which turns it back with round(scale120 * 100 / 120).
    CHECK(mab_scale120(100) == 120 && mab_scale120(200) == 240 && mab_scale120(125) == 150 &&
          mab_scale120(50) == 60 && mab_scale120(400) == 480);
    for (uint32_t pct = MAB_SCALE_PCT_MIN; pct <= MAB_SCALE_PCT_MAX; pct++)
        CHECK((uint32_t) lround(mab_scale120(pct) * 100.0 / 120.0) == pct);
    CHECK(mab_scale_pct(1.0) == 100 && mab_scale_pct(2.0) == 200 && mab_scale_pct(1.25) == 125 &&
          mab_scale_pct(0.5) == 50 && mab_scale_pct(1.333) == 133 && mab_scale_pct(1.15) == 115);

    // User space to pixels: the base point (40, 40) of the example lands on the pixel the host click names.
    mab_transform t = mab_user_to_device(512, 384, 256, 192);
    CHECK_NEAR(t.a * 40 + t.c * 40 + t.tx, 80);
    CHECK_NEAR(t.b * 40 + t.d * 40 + t.ty, 304);
    t = mab_user_to_device(256, 192, 256, 192);
    CHECK_NEAR(t.a * 40 + t.c * 40 + t.tx, 40);
    CHECK_NEAR(t.b * 40 + t.d * 40 + t.ty, 152);
    CHECK_NEAR(t.b, 0);
    CHECK_NEAR(t.c, 0);
    // 101 x 101 points at 125 percent are 127 x 127 pixels: the scale is the pixels over the points of each axis, so the far
    // corner of the window is the far corner of the backing, and the origin is the last row of an odd backing.
    t = mab_user_to_device(127, 127, 101, 101);
    CHECK_NEAR(t.a * 101 + t.tx, 127);
    CHECK_NEAR(t.d * 101 + t.ty, 0);
    CHECK_NEAR(t.d * 0 + t.ty, 127);
    t = mab_user_to_device(127, 255, 101, 203);
    CHECK_NEAR(t.a, 127 / 101.0);
    CHECK_NEAR(t.d, -255 / 203.0);
    CHECK_NEAR(t.ty, 255);

    // The pointer at CG global (140, 560) is the base point (40, 40) of the window.
    mab_rect frame = {100, 300, 256, 192};
    double bx, by;
    mab_global_to_base(140, 560, frame, 900, &bx, &by);
    CHECK_NEAR(bx, 40);
    CHECK_NEAR(by, 40);

    // Damage at scale 2, backing 512 x 384.
    mab_damage d;
    mab_damage_reset(&d);
    CHECK(mab_damage_pending(&d)); // a new backing is presented whole
    check_rect(mab_damage_take(&d, 512, 384), 0, 0, 512, 384);
    CHECK(!mab_damage_pending(&d));
    // (40, 40, 10, 10) points: x 80..100 and 304..284 from the top, with one pixel around.
    mab_damage_add(&d, (mab_rect){40, 40, 10, 10}, 256, 192, 512, 384);
    CHECK(mab_damage_pending(&d));
    mab_damage_add(&d, (mab_rect){100, 100, 10, 10}, 256, 192, 512, 384);
    check_rect(mab_damage_take(&d, 512, 384), 79, 163, 142, 142); // the union of the two: x 79..221, y 163..305
    CHECK(!mab_damage_pending(&d));
    mab_damage_add(&d, (mab_rect){40, 40, 10, 10}, 256, 192, 512, 384);
    check_rect(mab_damage_take(&d, 512, 384), 79, 283, 22, 22);
    mab_damage_mark_full(&d); // the pixels were handed out to be drawn anywhere, or a present failed
    CHECK(mab_damage_pending(&d));
    mab_damage_add(&d, (mab_rect){40, 40, 10, 10}, 256, 192, 512, 384);
    check_rect(mab_damage_take(&d, 512, 384), 0, 0, 512, 384);
    CHECK(!mab_damage_pending(&d));
    check_rect(mab_damage_take(&d, 512, 384), 0, 0, 512, 384); // nothing pending: whole, as a safe answer

    // Whole points at 125 percent: a 101 x 101 point window has 127 x 127 pixels, 1.2574 per point. (10, 10, 10, 10) is
    // x 12.57..25.15, and 114.43..101.85 from the top, with a pixel around each.
    mab_damage_add(&d, (mab_rect){10, 10, 10, 10}, 101, 101, 127, 127);
    check_rect(mab_damage_take(&d, 127, 127), 11, 100, 16, 16);
    // A window of 100 x 50 points with a backing of 200 x 75 pixels: 2 pixels per point across, 1.5 up. (10, 10, 10, 10) is x
    // 20..40, and 60..45 from the top.
    mab_damage_add(&d, (mab_rect){10, 10, 10, 10}, 100, 50, 200, 75);
    check_rect(mab_damage_take(&d, 200, 75), 19, 44, 22, 17);
    // A rectangle of fractional points: x 10.4..15.6 and y 20.4..25.6 of a 256 x 192 backing at scale 1.
    mab_damage_add(&d, (mab_rect){10.4, 20.4, 5.2, 5.2}, 256, 192, 256, 192);
    check_rect(mab_damage_take(&d, 256, 192), 9, 165, 8, 8);
    mab_damage_add(&d, (mab_rect){10, 10, 5, 5}, 0, 192, 256, 192); // a window with no size: everything
    CHECK(mab_damage_pending(&d));
    check_rect(mab_damage_take(&d, 256, 192), 0, 0, 256, 192);
    mab_damage_add(&d, (mab_rect){10, 10, 5, 5}, 256, 0, 256, 192); // no height: everything
    CHECK(mab_damage_pending(&d));
    check_rect(mab_damage_take(&d, 256, 192), 0, 0, 256, 192);

    // A present that failed leaves all pending, and showing the window flushes it; one that went through does not.
    mab_damage_mark_full(&d);
    (void) mab_damage_take(&d, 256, 192);
    CHECK(!mab_show_needs_flush(&d, 1));
    mab_damage_mark_full(&d); // what a failed present does
    CHECK(mab_show_needs_flush(&d, 1));
    CHECK(!mab_show_needs_flush(&d, 0)); // no backing yet: nothing to present
    mab_damage_reset(&d);
    (void) mab_damage_take(&d, 256, 192);
    mab_damage_add(&d, (mab_rect){10, 10, 5, 5}, 256, 192, 256, 192);
    CHECK(mab_show_needs_flush(&d, 1)); // a rectangle is pending as well
    (void) mab_damage_take(&d, 256, 192);

    // The inset rectangle x 16..80, y 24..56 of plan P3, at scale 1 in a 256 x 192 backing.
    mab_damage_add(&d, (mab_rect){16, 24, 64, 32}, 256, 192, 256, 192);
    check_rect(mab_damage_take(&d, 256, 192), 15, 135, 66, 34);

    // Cut to the backing, on every side.
    mab_damage_add(&d, (mab_rect){-10, -10, 300, 300}, 256, 192, 256, 192);
    CHECK(mab_damage_pending(&d));
    check_rect(mab_damage_take(&d, 256, 192), 0, 0, 256, 192);
    mab_damage_add(&d, (mab_rect){300, 10, 10, 10}, 256, 192, 256, 192); // right of the backing
    mab_damage_add(&d, (mab_rect){10, 300, 10, 10}, 256, 192, 256, 192); // above it
    mab_damage_add(&d, (mab_rect){-30, 10, 10, 10}, 256, 192, 256, 192); // left of it
    mab_damage_add(&d, (mab_rect){10, -30, 10, 10}, 256, 192, 256, 192); // below it
    mab_damage_add(&d, (mab_rect){257, 10, 5, 5}, 256, 192, 256, 192);   // only its margin touches the edge
    mab_damage_add(&d, (mab_rect){10, 193, 5, 5}, 256, 192, 256, 192);
    CHECK(!mab_damage_pending(&d));
    mab_damage_add(&d, (mab_rect){250, 0, 20, 5}, 256, 192, 256, 192); // partly inside, in the corner
    check_rect(mab_damage_take(&d, 256, 192), 249, 186, 7, 6);

    // Empty changes nothing; one that is not finite is everything.
    mab_damage_add(&d, (mab_rect){10, 10, 0, 5}, 256, 192, 256, 192);
    mab_damage_add(&d, (mab_rect){10, 10, 5, -1}, 256, 192, 256, 192);
    mab_damage_add(&d, (mab_rect){10, 10, 5, 0}, 256, 192, 256, 192);
    CHECK(!mab_damage_pending(&d));
    const mab_rect not_finite[] = {{NAN, 10, 5, 5},      {10, NAN, 5, 5},      {10, 10, NAN, 5},      {10, 10, 5, NAN},
                                   {INFINITY, 10, 5, 5}, {10, INFINITY, 5, 5}, {10, 10, INFINITY, 5}, {10, 10, 5, INFINITY}};
    for (unsigned i = 0; i < sizeof not_finite / sizeof *not_finite; i++) {
        mab_damage_add(&d, not_finite[i], 256, 192, 256, 192);
        CHECK(mab_damage_pending(&d));
        check_rect(mab_damage_take(&d, 256, 192), 0, 0, 256, 192);
    }

    // A backing that was replaced is presented whole again.
    mab_damage_reset(&d);
    CHECK(mab_damage_pending(&d));
    check_rect(mab_damage_take(&d, 100, 50), 0, 0, 100, 50);

    // A present that returns after the backing was replaced leaves the whole window to be presented again.
    CHECK(mab_present_result(4, 4, 1) == MAB_PRESENT_DONE);
    CHECK(mab_present_result(4, 4, 0) == MAB_PRESENT_KEEP);
    CHECK(mab_present_result(4, 5, 1) == MAB_PRESENT_REDO);
    CHECK(mab_present_result(4, 5, 0) == MAB_PRESENT_REDO);
    CHECK(mab_present_result(UINT64_MAX, 0, 1) == MAB_PRESENT_REDO);

    // A scale that went from 100 to 200 and back leaves a backing made at 200.
    CHECK(mab_scale_update(100, 200, 100) == MAB_SCALE_ANNOUNCE);
    CHECK(mab_scale_update(100, 200, 0) == MAB_SCALE_ANNOUNCE);
    CHECK(mab_scale_update(100, 100, 100) == MAB_SCALE_KEEP);
    CHECK(mab_scale_update(100, 100, 0) == MAB_SCALE_KEEP);
    CHECK(mab_scale_update(100, 100, 200) == MAB_SCALE_REBUILD);

    // The size the host is asked for when it made the window smaller than its minimum (min 200 x 100).
    double ww = 0, wh = 0;
    CHECK(mab_min_size_correction(50, 50, 200, 100, 0, 0, &ww, &wh) && ww == 200 && wh == 100);
    CHECK(mab_min_size_correction(50, 300, 200, 100, 0, 0, &ww, &wh) && ww == 200 && wh == 300); // only the short edge
    CHECK(mab_min_size_correction(300, 40, 200, 100, 0, 0, &ww, &wh) && ww == 300 && wh == 100);
    CHECK(!mab_min_size_correction(200, 100, 200, 100, 0, 0, &ww, &wh)); // at the minimum: nothing
    CHECK(!mab_min_size_correction(500, 400, 200, 100, 0, 0, &ww, &wh));
    CHECK(!mab_min_size_correction(50, 50, 0, 0, 0, 0, &ww, &wh)); // no minimum
    // The same too-small size again is not asked for again (a host that keeps it); another one is.
    CHECK(!mab_min_size_correction(50, 50, 200, 100, 50, 50, &ww, &wh));
    CHECK(mab_min_size_correction(60, 50, 200, 100, 50, 50, &ww, &wh) && ww == 200 && wh == 100);
    CHECK(!mab_min_size_correction(NAN, 50, 200, 100, 0, 0, &ww, &wh) && !mab_min_size_correction(50, 50, INFINITY, 100, 0, 0, &ww, &wh));

    CHECK_DONE();
}
