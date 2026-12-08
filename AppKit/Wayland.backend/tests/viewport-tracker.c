/*
 * Copyright (C) 2026 Darling Developers
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
#include "WaylandScale.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>

static int32_t fx(int pixels) { return pixels * 256; }

int main(void) {
    WaylandSwapchainViewportTracker t;
    int needsCommit = 0, needsUnset = 0;

    // 1a. Init(0, 0) + startup resize to 2560x1396 -> 0 trailing unsets from swap 1.
    WaylandViewportTrackerInit(&t, 0, 0);
    assert(WaylandViewportTrackerOnResize(&t, 2560, 1396) == 0);
    WaylandViewportTrackerOnFlush(&t, 2560, 1396, 0, 0, fx(2560), fx(1396),
                                  1280, 698, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);
    WaylandViewportTrackerOnFlush(&t, 2560, 1396, 0, 0, fx(2560), fx(1396),
                                  1280, 698, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 0);
    assert(needsUnset == 0);

    // 1b. Pre-scale swap at 621x728 before resizing up to 2560x1396 converges after 4 target swaps.
    WaylandViewportTrackerInit(&t, 0, 0);
    assert(WaylandViewportTrackerOnResize(&t, 621, 728) == 0);
    WaylandViewportTrackerOnFlush(&t, 621, 728, 0, 0, fx(621), fx(728),
                                  621, 728, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);
    assert(WaylandViewportTrackerOnResize(&t, 2560, 1396) == 0);
    for (int i = 1; i <= 3; i++) {
        WaylandViewportTrackerOnFlush(&t, 2560, 1396, 0, 0, fx(2560), fx(1396),
                                      1280, 698, 0, &needsCommit, &needsUnset);
        assert(needsCommit == 1);
        assert(needsUnset == 1);
        WaylandViewportTrackerMarkUnset(&t);
    }
    // 4th swap reaches steady state: still commits once to clear swap 3's unset, no trailing unset.
    WaylandViewportTrackerOnFlush(&t, 2560, 1396, 0, 0, fx(2560), fx(1396),
                                  1280, 698, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);
    // 5th+ swap: neither viewport commit nor trailing unset needed.
    WaylandViewportTrackerOnFlush(&t, 2560, 1396, 0, 0, fx(2560), fx(1396),
                                  1280, 698, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 0);
    assert(needsUnset == 0);

    // 2. Clip rect change without resize re-commits crop without trailing unset.
    WaylandViewportTrackerOnFlush(&t, 2560, 1396, fx(100), 0, fx(2000), fx(1396),
                                  1000, 698, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);

    // 3. Pending surface state (e.g. opaque region / colorspace) triggers commit without unset.
    WaylandViewportTrackerOnFlush(&t, 2560, 1396, fx(100), 0, fx(2000), fx(1396),
                                  1000, 698, 1, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);

    // 4. Grow after convergence (120x80 -> 320x180).
    WaylandViewportTrackerInit(&t, 120, 80);
    for (int i = 0; i < 4; i++) {
        WaylandViewportTrackerOnFlush(&t, 120, 80, 0, 0, fx(120), fx(80),
                                      120, 80, 0, &needsCommit, &needsUnset);
        if (needsUnset) WaylandViewportTrackerMarkUnset(&t);
    }
    assert(needsUnset == 0);
    // Resize up does not require immediate unset because committed 120x80 fits in 120x80 and 320x180.
    assert(WaylandViewportTrackerOnResize(&t, 320, 180) == 0);
    // Old pre-resize swap stays within 120x80.
    WaylandViewportTrackerOnFlush(&t, 120, 80, 0, 0, fx(120), fx(80),
                                  320, 180, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);
    // Once 320x180 backbuffer attaches, trailing unset stays armed for 3 swaps until 4th stabilizes.
    for (int i = 1; i <= 3; i++) {
        WaylandViewportTrackerOnFlush(&t, 320, 180, 0, 0, fx(320), fx(180),
                                      320, 180, 0, &needsCommit, &needsUnset);
        assert(needsCommit == 1);
        assert(needsUnset == 1);
        WaylandViewportTrackerMarkUnset(&t);
    }
    WaylandViewportTrackerOnFlush(&t, 320, 180, 0, 0, fx(320), fx(180),
                                  320, 180, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);

    // 5. Shrink after convergence (320x180 -> 90x60) requires immediate unset!
    assert(WaylandViewportTrackerOnResize(&t, 90, 60) == 1);
    WaylandViewportTrackerMarkUnset(&t);
    // Second resize call while unset is already pending does not duplicate it.
    assert(WaylandViewportTrackerOnResize(&t, 90, 60) == 0);
    // If an old 320x180 buffer swaps before the 90x60 one, keep trailing unset armed.
    WaylandViewportTrackerOnFlush(&t, 320, 180, 0, 0, fx(320), fx(180),
                                  90, 60, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 1);
    WaylandViewportTrackerMarkUnset(&t);
    // Now 90x60 attaches: fits within minWidth 90 on swap 1..4 without needing unset!
    WaylandViewportTrackerOnFlush(&t, 90, 60, 0, 0, fx(90), fx(60),
                                  90, 60, 0, &needsCommit, &needsUnset);
    assert(needsCommit == 1);
    assert(needsUnset == 0);

    // 6. Shrink then grow oscillation before swap leaves minWidth clamped.
    assert(WaylandViewportTrackerOnResize(&t, 40, 40) == 1);
    WaylandViewportTrackerMarkUnset(&t);
    assert(t.minWidth == 40 && t.minHeight == 40);
    assert(WaylandViewportTrackerOnResize(&t, 320, 180) == 0);
    assert(t.stableSwaps == 0);
    assert(t.minWidth == 40 && t.minHeight == 40);

    // 7. Fixed-point ceil boundary checks (including near INT32_MAX).
    assert(WaylandViewportTrackerFixedCeil64(-256) == 0);
    assert(WaylandViewportTrackerFixedCeil64(0) == 0);
    assert(WaylandViewportTrackerFixedCeil64(1) == 1);
    assert(WaylandViewportTrackerFixedCeil64(256) == 1);
    assert(WaylandViewportTrackerFixedCeil64(257) == 2);
    assert(WaylandViewportTrackerFixedCeil64((int64_t)INT32_MAX + 256) > 0);

    puts("PASS");
    return 0;
}
