/*
 * This file is part of Darling.
 *
 * Copyright (C) 2027 Lubos Dolezel
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "../AppKit/NSDiffableDataSourcePlan.h"
#include <assert.h>
#include <stdio.h>
#include <time.h>

static unsigned long nextRandom(unsigned long *state)
{
    *state = (*state * 1664525UL + 1013904223UL) & 0xFFFFFFFFUL;
    return *state >> 8;
}

static size_t bruteForce(const size_t *positions, size_t count)
{
    size_t longest = 0;
    for (unsigned subset = 0; subset < (1U << count); subset++) {
        size_t length = 0;
        size_t previous = 0;
        for (size_t i = 0; i < count; i++) {
            if (!(subset & (1U << i)))
                continue;
            if (positions[i] == (size_t)-1 || (length != 0 && positions[i] <= previous)) {
                length = 0;
                break;
            }
            previous = positions[i];
            length++;
        }
        if (length > longest)
            longest = length;
    }
    return longest;
}

static size_t makeSnapshot(size_t *identifiers, unsigned long *state)
{
    size_t count = 0;
    for (size_t i = 0; i < 10; i++) {
        if (nextRandom(state) % 4 == 0)
            continue;
        size_t position = nextRandom(state) % (count + 1);
        if (position != count)
            identifiers[count] = identifiers[position];
        identifiers[position] = i;
        count++;
    }
    return count;
}

static void testRandomSnapshots(void)
{
    unsigned long state = 17;
    for (unsigned trial = 0; trial < 1000; trial++) {
        size_t oldItems[10], newItems[10], positions[10], tails[10], predecessors[10], result[10];
        enum NSDiffableEdit edits[10];
        const size_t oldCount = trial == 0 ? 0 : makeSnapshot(oldItems, &state);
        const size_t newCount = trial == 1 ? 0 : makeSnapshot(newItems, &state);
        size_t shared = 0;
        for (size_t i = 0; i < newCount; i++) {
            size_t j = 0;
            while (j < oldCount && oldItems[j] != newItems[i])
                j++;
            positions[i] = j == oldCount ? (size_t)-1 : j;
            shared += j != oldCount;
        }
        NSDiffableBuildPlan(positions, newCount, edits, tails, predecessors);
        size_t kept = 0;
        size_t oldIndex = 0;
        for (size_t i = 0; i < newCount; i++) {
            assert((edits[i] == NSDiffableInsert) == (positions[i] == (size_t)-1));
            if (edits[i] != NSDiffableKeep) {
                result[i] = edits[i] == NSDiffableMove ? oldItems[positions[i]] : newItems[i];
                continue;
            }
            while (oldIndex < oldCount) {
                size_t j = 0;
                while (j < newCount && (positions[j] != oldIndex || edits[j] != NSDiffableKeep))
                    j++;
                if (j < newCount)
                    break;
                oldIndex++;
            }
            assert(oldIndex < oldCount);
            result[i] = oldItems[oldIndex++];
            kept++;
        }
        for (size_t i = 0; i < newCount; i++)
            assert(result[i] == newItems[i]);
        assert(kept <= shared);
        const size_t editsNeeded = oldCount + newCount - shared - kept;
        assert(editsNeeded == oldCount + newCount - shared - bruteForce(positions, newCount));
    }
    puts("1,000 random snapshot pairs matched exhaustive subsequence search");
}

static void measure(size_t count)
{
    static size_t positions[20000], tails[20000], predecessors[20000];
    static enum NSDiffableEdit edits[20000];
    unsigned long state = 73;
    for (size_t i = 0; i < count; i++) {
        size_t j = nextRandom(&state) % (i + 1);
        if (j != i)
            positions[i] = positions[j];
        positions[j] = i;
    }
    clock_t start = clock();
    size_t kept = 0;
    for (int pass = 0; pass < 100; pass++) {
        NSDiffableBuildPlan(positions, count, edits, tails, predecessors);
        kept += edits[pass] == NSDiffableKeep;
    }
    printf("%zu items, %.3f ms per plan (%zu sampled keeps)\n",
           count, (clock() - start) * 10.0 / CLOCKS_PER_SEC, kept);
}

int main(void)
{
    testRandomSnapshots();
    measure(5000);
    measure(10000);
    measure(20000);
    return 0;
}
