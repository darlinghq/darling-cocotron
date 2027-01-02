/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

// Host test of the present planning, the status classes and the retry counting: plans/gui-backend-contract.md
// section 7 (full frame or one rectangle, 16 rectangles, retries after 50, 100, 200, 400 and 800 ms).

#include <string.h>

#include "CGSMacOSPresent.h"
#include "check.h"

static int owner_a, owner_b;

static cgs_backing backing(void) {
    cgs_backing b;
    memset(&b, 0, sizeof b);
    b.bytes = &owner_a;
    b.owner = &owner_a;
    b.w = 512;
    b.h = 384;
    b.row_bytes = 2048;
    b.scale_pct = 200;
    return b;
}

int main(void) {
    cgs_backing b = backing();
    CHECK(cgs_present_precheck(&b, 1024, 768) == CGS_PRECHECK_OK);
    cgs_backing t = b;
    t.bytes = NULL;
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_NO_BYTES);
    t = b;
    t.owner = NULL;
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_NO_OWNER);
    t = b;
    t.row_bytes = 2050; // not a multiple of 4
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_ROW_BYTES);
    t.row_bytes = 2044; // below 4 * width
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_ROW_BYTES);
    t = b;
    t.w = 0;
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_SIZE);
    CHECK(cgs_present_precheck(&b, 511, 768) == CGS_PRECHECK_SIZE && cgs_present_precheck(&b, 1024, 383) == CGS_PRECHECK_SIZE);
    t = b;
    t.w = 1024;
    t.h = 768;
    t.row_bytes = 4096;
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_OK);
    t.w = 100;
    t.h = 4096;
    t.row_bytes = 1u << 20; // times 4096 rows is 4 GiB, one more than the buffer size can say
    CHECK(cgs_present_precheck(&t, 4096, 4096) == CGS_PRECHECK_TOO_BIG);
    t = b;
    t.scale_pct = 0;
    CHECK(cgs_present_precheck(&t, 1024, 768) == CGS_PRECHECK_SCALE);

    // The first present of a backing is a full frame, whatever the damage says; then the damage is one rectangle.
    cgs_present_plan p;
    dh_rect damage = {31, 271, 130, 66};
    cgs_backing last = b;
    last.presented = 0;
    cgs_present_plan_make(&last, &b, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 0);
    last.presented = 1;
    cgs_present_plan_make(&last, &b, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 1 && p.rect.x == 31 && p.rect.y == 271 && p.rect.w == 130 && p.rect.h == 66);
    cgs_present_plan_make(&last, &b, CGS_DAMAGE_EMPTY, damage, &p);
    CHECK(!p.call);
    cgs_present_plan_make(&last, &b, CGS_DAMAGE_FULL, damage, &p);
    CHECK(p.call && p.n_rects == 0);

    // A replaced backing is a full frame: another pointer, owner, size, stride or scale.
    cgs_backing now = b;
    now.bytes = &owner_b;
    cgs_present_plan_make(&last, &now, CGS_DAMAGE_EMPTY, damage, &p);
    CHECK(p.call && p.n_rects == 0);
    now = b;
    now.owner = &owner_b;
    cgs_present_plan_make(&last, &now, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 0);
    now = b;
    now.w = 256;
    cgs_present_plan_make(&last, &now, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 0);
    now = b;
    now.h = 192;
    cgs_present_plan_make(&last, &now, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 0);
    now = b;
    now.row_bytes = 4096;
    cgs_present_plan_make(&last, &now, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 0);
    now = b;
    now.scale_pct = 100;
    cgs_present_plan_make(&last, &now, CGS_DAMAGE_RECT, damage, &p);
    CHECK(p.call && p.n_rects == 0);

    // The list form: 0, 1 and 16 rectangles go as they are, 17 is a full frame, and the rectangles are never NULL with
    // a count.
    dh_rect list[17];
    memset(list, 0, sizeof list);
    uint32_t counts[] = {0, 1, 16, 17};
    uint32_t sent[] = {0, 1, 16, 0};
    for (unsigned i = 0; i < 4; i++) {
        cgs_present_plan_list(list, counts[i], &p);
        CHECK(p.call && p.n_rects == sent[i]);
    }
    cgs_present_plan_list(NULL, 3, &p);
    CHECK(p.call && p.n_rects == 0);

    CHECK(cgs_status_classify(DH_OK) == CGS_STATUS_OK && cgs_status_classify(DH_E_TIMEOUT) == CGS_STATUS_TIMEOUT &&
          cgs_status_classify(DH_E_LIMIT) == CGS_STATUS_LIMIT && cgs_status_classify(DH_E_HANDLE) == CGS_STATUS_HANDLE &&
          cgs_status_classify(DH_E_DISCONNECTED) == CGS_STATUS_LOST &&
          cgs_status_classify(DH_E_PROVIDER_GONE) == CGS_STATUS_LOST && cgs_status_classify(DH_E_INVAL) == CGS_STATUS_BUG &&
          cgs_status_classify(DH_E_FAULT) == CGS_STATUS_BUG && cgs_status_classify(DH_E_TOO_BIG) == CGS_STATUS_BUG &&
          cgs_status_classify(DH_E_PROVIDER) == CGS_STATUS_OTHER && cgs_status_classify(DH_E_UNSUPPORTED) == CGS_STATUS_OTHER);

    // Five retries, then the series is over; a timeout while the timer is armed arms nothing.
    cgs_retry r = {0, 0};
    int expected[] = {50, 100, 200, 400, 800};
    for (unsigned i = 0; i < 5; i++) {
        CHECK(cgs_retry_failed(&r) == expected[i]);
        CHECK(cgs_retry_failed(&r) == CGS_RETRY_NONE); // another timeout while armed
        cgs_retry_fired(&r);
    }
    CHECK(cgs_retry_failed(&r) == CGS_RETRY_EXHAUSTED);
    CHECK(cgs_retry_failed(&r) == 50); // the next flush starts a new series
    CHECK(cgs_retry_succeeded(&r) == 1 && cgs_retry_succeeded(&r) == 0); // an armed timer is to be cancelled, once
    CHECK(cgs_retry_failed(&r) == 50); // success restarted the series
    cgs_retry_fired(&r);
    CHECK(cgs_retry_failed(&r) == 100);
    cgs_retry_cancel(&r);
    CHECK(!r.armed && cgs_retry_failed(&r) == 50);
    CHECK_DONE();
}
