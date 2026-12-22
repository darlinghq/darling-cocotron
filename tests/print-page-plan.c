/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Host test (no display server, no Darling) of the pages NSPrintOperation prints and their order, in
// NSPrintPagePlan.h. Build and run from the repository root:
//   cc -o print-page-plan tests/print-page-plan.c && ./print-page-plan
#include "../AppKit/NSPrintPagePlan.h"
#include <stdio.h>

static int checks, failures;
#define CHECK(x) do { checks++; if (!(x)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #x); } } while (0)

static int is(DarlingPageSpan span, long first, long count) { return span.first == first && span.count == count; }

// A view with pages up to *last
static int upTo(void *last, long page) { return page <= *(long *) last; }

int main(void) {
    DarlingPageSpan five = {1, 5}, offset = {10, 3}, unknown = {1, LONG_MAX}, none = {1, 0};

    // all pages: the selection does not matter
    CHECK(is(DarlingPrintedPages(five, 1, 2, 3), 1, 5));
    CHECK(is(DarlingPrintedPages(offset, 1, 1, 1), 10, 3));
    // a selection
    CHECK(is(DarlingPrintedPages(five, 0, 2, 4), 2, 3));
    CHECK(is(DarlingPrintedPages(five, 0, 3, 3), 3, 1));
    // is limited to the pages the view has, whichever number they start at
    CHECK(is(DarlingPrintedPages(five, 0, 4, 99), 4, 2));
    CHECK(is(DarlingPrintedPages(offset, 0, 1, 11), 10, 2));
    CHECK(is(DarlingPrintedPages(five, 0, 1, LONG_MAX), 1, 5));
    CHECK(DarlingPrintedPages(five, 0, 6, 9).count == 0);
    CHECK(DarlingPrintedPages(five, 0, 4, 2).count == 0);
    CHECK(DarlingPrintedPages(none, 0, 1, 1).count == 0);
    // while the number of pages is not known
    CHECK(is(DarlingPrintedPages(unknown, 1, 1, 1), 1, LONG_MAX));
    CHECK(is(DarlingPrintedPages(unknown, 0, 3, 4), 3, 2));
    CHECK(is(DarlingPrintedPages(unknown, 0, 1, LONG_MAX), 1, LONG_MAX));
    CHECK(is(DarlingPrintedPages((DarlingPageSpan){2, LONG_MAX}, 0, 3, LONG_MAX), 3, LONG_MAX));
    CHECK(is(DarlingPrintedPages((DarlingPageSpan){2, LONG_MAX}, 0, 3, 5), 3, 3));
    // a selection without a last page goes to the end of the view
    CHECK(is(DarlingPrintedPages(five, 0, 2, LONG_MAX), 2, 4));

    // a selection without a last page is not given the 1 of a view that does not know its pages
    CHECK(!DarlingFillsLastPage(0, 0));
    CHECK(DarlingFillsLastPage(0, 1));
    CHECK(DarlingFillsLastPage(1, 0));
    CHECK(DarlingSelectedLast(0, 0, 0) == LONG_MAX);
    CHECK(DarlingSelectedLast(0, 1, 3) == 3);
    CHECK(DarlingSelectedLast(1, 1, 3) == LONG_MAX);
    CHECK(is(DarlingPrintedPages(five, 0, 2, DarlingSelectedLast(0, 0, 0)), 2, 4));

    // a view that does not know its count: counted to its last page or the selected one
    long last = 4, endless = LONG_MAX;
    DarlingPageSpan counted = DarlingCountedPages(2, LONG_MAX, upTo, &last);
    CHECK(is(counted, 2, 3));
    CHECK(DarlingPageAtIndex(counted, 0, 0) == 2);
    CHECK(DarlingPageAtIndex(counted, 0, 1) == 4);
    CHECK(is(DarlingCountedPages(1, 3, upTo, &endless), 1, 3));
    CHECK(is(DarlingPrintedPages(DarlingCountedPages(1, 3, upTo, &endless), 0, 2, 3), 2, 2));
    CHECK(DarlingCountedPages(5, LONG_MAX, upTo, &last).count == 0);
    CHECK(DarlingCountedPages(3, 2, upTo, &last).count == 0);
    CHECK(is(DarlingCountedPages(LONG_MAX - 1, LONG_MAX, upTo, &endless), LONG_MAX - 1, 2));

    // the order
    CHECK(DarlingPageAtIndex(offset, 0, 0) == 10);
    CHECK(DarlingPageAtIndex(offset, 2, 0) == 12);
    CHECK(DarlingPageAtIndex(offset, 0, 1) == 12);
    CHECK(DarlingPageAtIndex(offset, 2, 1) == 10);

    if (checks != 35) {
        fprintf(stderr, "FAIL print-page-plan: %d checks ran, 35 expected\n", checks);
        return 1;
    }
    printf("%s print-page-plan\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
