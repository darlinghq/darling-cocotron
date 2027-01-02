/*
 * This file is part of Darling.
 *
 * Copyright (C) 2027 Lubos Dolezel
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef NS_COLLECTION_VIEW_GRID_GEOMETRY_H
#define NS_COLLECTION_VIEW_GRID_GEOMETRY_H

#include <math.h>
#include <stddef.h>

typedef struct {
    double x, y, width, height;
} NSCollectionGridRect;

typedef struct {
    size_t items, columns, rows;
    double width, height;
    double itemWidth, itemHeight;
    double columnStep, rowStep;
    double left, top;
    int rightToLeft;
} NSCollectionGrid;

// Limits for the size of an item and the distances between items; a maximum of 0 is none
typedef struct {
    double minWidth, maxWidth, minHeight, maxHeight;
    double horizontalGap, verticalGap;
    double left, top, right, bottom;
} NSCollectionGridRules;

static inline double NSCollectionGridItemLength(double available, size_t count, double gap, double minimum, double maximum)
{
    double length = fmax(0, fmax(minimum, (available - (count - 1) * gap) / count));
    return maximum > 0 ? fmin(length, fmax(minimum, maximum)) : length;
}

// The items share the width and the height of the visible area, as far as their limits allow.
static inline NSCollectionGrid NSCollectionMakeGrid(size_t items, size_t maxColumns, size_t maxRows,
                                                    double width, double height, NSCollectionGridRules rules, int rtl)
{
    NSCollectionGrid grid = {0};
    grid.width = fmax(0, width);
    grid.rightToLeft = rtl;
    if (items == 0)
        return grid;

    const double insideWidth = fmax(0, width - rules.left - rules.right);
    const double insideHeight = fmax(0, height - rules.top - rules.bottom);
    size_t columns = maxColumns != 0 && maxColumns < items ? maxColumns : items;
    const double step = rules.minWidth + rules.horizontalGap;
    if (step > 0) {
        const double fit = floor((insideWidth + rules.horizontalGap) / step);
        if (fit < (double) columns)
            columns = fit >= 1 ? (size_t) fit : 1;
    }

    size_t rows = (items - 1) / columns + 1;
    grid.items = items;
    if (maxRows != 0 && rows > maxRows) {
        rows = maxRows;
        grid.items = rows * columns;
    }
    grid.rows = rows;
    grid.columns = columns;
    grid.itemWidth = NSCollectionGridItemLength(insideWidth, columns, rules.horizontalGap, rules.minWidth, rules.maxWidth);
    grid.itemHeight = NSCollectionGridItemLength(insideHeight, rows, rules.verticalGap, rules.minHeight, rules.maxHeight);
    grid.columnStep = grid.itemWidth + rules.horizontalGap;
    grid.rowStep = grid.itemHeight + rules.verticalGap;
    grid.left = rtl ? rules.right : rules.left;
    grid.top = rules.top;
    grid.height = rules.top + rows * grid.itemHeight + (rows - 1) * rules.verticalGap + rules.bottom;
    return grid;
}

// QUIRK: items have whole coordinates: x is rounded, half a point in the width and in the lower edge is dropped, half a point in the
// height is added. Not documented. Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2).
// Test: tests/appkit-collection-layout-geometry.c
static inline NSCollectionGridRect NSCollectionGridItemRect(NSCollectionGrid grid, size_t item)
{
    NSCollectionGridRect rect = {0};
    if (item >= grid.items)
        return rect;
    const size_t row = item / grid.columns;
    const size_t column = item % grid.columns;
    double x = grid.left + column * grid.columnStep;
    if (grid.rightToLeft)
        x = grid.width - x - grid.itemWidth;
    rect.x = floor(x + 0.5);
    rect.width = ceil(grid.itemWidth - 0.5);
    rect.height = floor(grid.itemHeight + 0.5);
    rect.y = ceil(grid.top + row * grid.rowStep + grid.itemHeight - 0.5) - rect.height;
    return rect;
}

#endif
