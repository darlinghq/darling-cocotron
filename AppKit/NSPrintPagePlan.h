/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Which pages NSPrintOperation prints and in which order. Plain C, so that tests/print-page-plan.c can
// check it on the host.
#ifndef DARLING_NSPRINTPAGEPLAN_H
#define DARLING_NSPRINTPAGEPLAN_H

#include <limits.h>

// Page numbers first to first + count - 1. A count of LONG_MAX (NSIntegerMax) means "not known yet".
typedef struct {
    long first;
    long count;
} DarlingPageSpan;

// The last page of the selection; LONG_MAX when there is no selection or it has no last page.
static inline long DarlingSelectedLast(int allPages, int hasLast, long last) {
    return allPages || !hasLast ? LONG_MAX : last;
}

// The pages of the view that are printed: all of them, or those from selectionFirst to selectionLast
// (NSPrintFirstPage and NSPrintLastPage when NSPrintAllPages is NO) that the view has.
static inline DarlingPageSpan DarlingPrintedPages(DarlingPageSpan view, int allPages, long selectionFirst,
                                                  long selectionLast) {
    if (allPages)
        return view;

    long viewLast = view.count <= 0 ? view.first - 1
                    : view.first > 0 && view.count > LONG_MAX - view.first ? LONG_MAX
                                                                           : view.first + (view.count - 1);
    DarlingPageSpan span;
    span.first = selectionFirst > view.first ? selectionFirst : view.first;
    long last = selectionLast < viewLast ? selectionLast : viewLast;
    if (view.count == LONG_MAX && selectionLast == LONG_MAX)
        span.count = LONG_MAX;
    else
        span.count = last < span.first ? 0 : last - span.first + 1;
    return span;
}

// The pages of span up to the first one that hasPage denies: a view that gives the rectangles of its pages ends
// with an empty one, whatever number of pages it reports.
static inline DarlingPageSpan DarlingCountedPages(DarlingPageSpan span, int (*hasPage)(void *, long), void *context) {
    long count = 0;
    while (count < span.count && hasPage(context, span.first + count)) {
        count++;
        if (span.first + (count - 1) == LONG_MAX)
            break;
    }
    span.count = count;
    return span;
}

// The number of the page produced at position index (0 to count - 1). Only the descending page order
// changes the order in which the pages are produced.
static inline long DarlingPageAtIndex(DarlingPageSpan span, long index, int descending) {
    return descending ? span.first + (span.count - 1 - index) : span.first + index;
}

#endif
