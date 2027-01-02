/*
 * This file is part of Darling.
 *
 * Copyright (C) 2027 Lubos Dolezel
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Geometry of the grid layout and of the layout between two others. The frames of the grid were observed on macOS 10.14.4 and 26.7.3
// with a collection view 285 points wide in a scroll view 300 points high.

#include "../AppKit/NSCollectionViewGridGeometry.h"
#include "../../../private-frameworks/UIFoundation/src/NSCollectionViewTransitionGeometry.h"
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void expectFrame(int line, NSCollectionGrid grid, size_t item, double x, double y, double width, double height)
{
    NSCollectionGridRect rect = NSCollectionGridItemRect(grid, item);
    if (rect.x != x || rect.y != y || rect.width != width || rect.height != height) {
        printf("FAIL %d: item %zu {%g, %g, %g, %g} instead of {%g, %g, %g, %g}\n", line, item, rect.x, rect.y, rect.width, rect.height,
               x, y, width, height);
        failures++;
    }
}
#define FRAME(...) expectFrame(__LINE__, __VA_ARGS__)

int main(void)
{
    NSCollectionGridRules rules = {.minWidth = 70, .maxWidth = 90.5, .minHeight = 40, .maxHeight = 60,
                                   .horizontalGap = 5, .verticalGap = 7, .left = 4, .top = 3, .right = 6, .bottom = 5};
    NSCollectionGrid grid = NSCollectionMakeGrid(5, 0, 0, 285, 300, rules, 0);
    CHECK(grid.columns == 3 && grid.rows == 2 && grid.items == 5 && grid.height == 135);
    FRAME(grid, 0, 4, 3, 88, 60);
    FRAME(grid, 1, 97, 3, 88, 60);
    FRAME(grid, 2, 191, 3, 88, 60);
    FRAME(grid, 3, 4, 70, 88, 60);
    FRAME(grid, 4, 97, 70, 88, 60);
    FRAME(grid, 5, 0, 0, 0, 0);

    // no maximum
    rules.maxWidth = rules.maxHeight = 0;
    grid = NSCollectionMakeGrid(5, 0, 0, 285, 300, rules, 0);
    FRAME(grid, 0, 4, 2, 88, 143);
    FRAME(grid, 4, 97, 152, 88, 143);
    grid = NSCollectionMakeGrid(5, 2, 0, 285, 300, rules, 0);
    FRAME(grid, 0, 4, 3, 135, 93);
    FRAME(grid, 1, 144, 3, 135, 93);
    FRAME(grid, 2, 4, 102, 135, 93);
    FRAME(grid, 4, 4, 202, 135, 93);
    grid = NSCollectionMakeGrid(5, 2, 2, 285, 300, rules, 0);
    CHECK(grid.items == 4);
    FRAME(grid, 0, 4, 2, 135, 143);

    // without any rules the items share the width
    NSCollectionGridRules none = {0};
    grid = NSCollectionMakeGrid(5, 0, 0, 285, 300, none, 0);
    FRAME(grid, 0, 0, 0, 57, 300);
    FRAME(grid, 4, 228, 0, 57, 300);
    grid = NSCollectionMakeGrid(0, 0, 0, 285, 300, rules, 0);
    CHECK(grid.items == 0 && grid.height == 0);
    FRAME(grid, 0, 0, 0, 0, 0);

    // from right to left the first item is at the right edge
    grid = NSCollectionMakeGrid(5, 0, 0, 285, 300, none, 1);
    FRAME(grid, 0, 228, 0, 57, 300);
    FRAME(grid, 4, 0, 0, 57, 300);

    CHECK(NSCollectionInterpolate(4.25, 24.75, 0) == 4.25);
    CHECK(NSCollectionInterpolate(4.25, 24.75, 0.5) == 14.5);
    CHECK(NSCollectionInterpolate(4.25, 24.75, 1) == 24.75);
    CHECK(NSCollectionInterpolate(24.75, 4.25, 0.25) == 19.625);
    NSCollectionTransitionRect start = {0, 10, 20, 30}, end = {100, 20, 0, 40};
    NSCollectionTransitionRect half = NSCollectionInterpolateRect(start, end, 0.5);
    CHECK(half.x == 50 && half.y == 15 && half.width == 10 && half.height == 35);
    CHECK(NSCollectionInterpolateRect(start, end, -1).width == 20);
    CHECK(NSCollectionInterpolateRect(start, end, 2).width == 0);

    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
