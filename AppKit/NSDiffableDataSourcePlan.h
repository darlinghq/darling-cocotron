/*
 * This file is part of Darling.
 *
 * Copyright (C) 2027 Lubos Dolezel
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef NS_DIFFABLE_DATA_SOURCE_PLAN_H
#define NS_DIFFABLE_DATA_SOURCE_PLAN_H

#include <stddef.h>

enum NSDiffableEdit {
    NSDiffableKeep,
    NSDiffableInsert,
    NSDiffableMove
};

// oldPositions gives each new identifier's old position, or (size_t)-1 for
// an insertion. The caller reports deletions from the old identifiers absent
// in the new list. Positions of surviving identifiers must be unique.
static inline void NSDiffableBuildPlan(const size_t *oldPositions, size_t count,
                                      enum NSDiffableEdit *edits, size_t *tails,
                                      size_t *predecessors)
{
    size_t length = 0;
    for (size_t i = 0; i < count; i++) {
        const size_t old = oldPositions[i];
        if (old == (size_t)-1) {
            edits[i] = NSDiffableInsert;
            continue;
        }

        // Find the longest increasing subsequence. Its members can all stay
        // in place relative to each other, and no larger set can do so.
        size_t first = 0;
        size_t end = length;
        while (first < end) {
            const size_t middle = first + (end - first) / 2;
            if (oldPositions[tails[middle]] < old)
                first = middle + 1;
            else
                end = middle;
        }
        predecessors[i] = first == 0 ? (size_t)-1 : tails[first - 1];
        tails[first] = i;
        if (first == length)
            length++;
        edits[i] = NSDiffableMove;
    }
    if (length != 0) {
        size_t i = tails[length - 1];
        while (i != (size_t)-1) {
            edits[i] = NSDiffableKeep;
            i = predecessors[i];
        }
    }
}

#endif
