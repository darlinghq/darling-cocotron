/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/

#include <string.h>

#include "CGSMacOSOrder.h"
#include "check.h"

// The list after one placement, written as the ids front to back, 0 ended.
static int place(const int32_t *start, int32_t id, cgs_order_mode mode, int32_t relative, const int32_t *want) {
    int32_t ids[8] = {0};
    size_t count = 0;
    while (start[count] != 0) {
        ids[count] = start[count];
        count++;
    }
    size_t now = cgs_order_place(ids, count, id, mode, relative);
    size_t n = 0;
    while (want[n] != 0)
        n++;
    return now == n && memcmp(ids, want, n * sizeof *ids) == 0;
}

int main(void) {
    enum { A = 1, B, C, D };
    // Index 0 is the front. A is below B: it goes behind B, and B is now in front (the position of B is taken after A
    // is out of the list).
    CHECK(place((int32_t[]){A, B, C, 0}, A, CGS_ORDER_BELOW, B, (int32_t[]){B, A, C, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, A, CGS_ORDER_ABOVE, C, (int32_t[]){B, A, C, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, C, CGS_ORDER_ABOVE, A, (int32_t[]){C, A, B, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, C, CGS_ORDER_BELOW, A, (int32_t[]){A, C, B, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, C, CGS_ORDER_ABOVE, 0, (int32_t[]){C, A, B, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, A, CGS_ORDER_BELOW, 0, (int32_t[]){B, C, A, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, B, CGS_ORDER_OUT, 0, (int32_t[]){A, C, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, D, CGS_ORDER_OUT, 0, (int32_t[]){A, B, C, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, D, CGS_ORDER_ABOVE, 0, (int32_t[]){D, A, B, C, 0}));
    CHECK(place((int32_t[]){A, B, C, 0}, D, CGS_ORDER_BELOW, B, (int32_t[]){A, B, D, C, 0}));
    CHECK(place((int32_t[]){0}, A, CGS_ORDER_ABOVE, B, (int32_t[]){A, 0})); // empty list, relative not in it
    CHECK(place((int32_t[]){A, B, 0}, A, CGS_ORDER_ABOVE, A, (int32_t[]){A, B, 0})); // relative to itself: front
    CHECK(place((int32_t[]){A, B, C, 0}, B, CGS_ORDER_ABOVE, D, (int32_t[]){B, A, C, 0})); // relative not in list
    CHECK(place((int32_t[]){A, B, C, 0}, B, CGS_ORDER_BELOW, D, (int32_t[]){A, C, B, 0}));

    // Which orders are told to the host as a SHOW (front and key). A window that is not shown is always shown; a shown one only
    // when the order asks for the front: a child window put next to its parent when the parent loses the focus, or a window sent
    // to the back, must not take the keyboard again.
    CHECK(cgs_order_needs_show(0, CGS_ORDER_IN, 0) && cgs_order_needs_show(0, CGS_ORDER_ABOVE, 0) &&
          cgs_order_needs_show(0, CGS_ORDER_ABOVE, B) && cgs_order_needs_show(0, CGS_ORDER_BELOW, B) &&
          cgs_order_needs_show(0, CGS_ORDER_BELOW, 0));
    CHECK(cgs_order_needs_show(1, CGS_ORDER_IN, 0) && cgs_order_needs_show(1, CGS_ORDER_ABOVE, 0));
    CHECK(!cgs_order_needs_show(1, CGS_ORDER_ABOVE, B) && !cgs_order_needs_show(1, CGS_ORDER_BELOW, B) &&
          !cgs_order_needs_show(1, CGS_ORDER_BELOW, 0));
    CHECK(!cgs_order_needs_show(0, CGS_ORDER_OUT, 0) && !cgs_order_needs_show(1, CGS_ORDER_OUT, 0));
    // In is the front, as the list has it.
    CHECK(place((int32_t[]){A, B, C, 0}, C, CGS_ORDER_IN, 0, (int32_t[]){C, A, B, 0}));
    CHECK_DONE();
}
