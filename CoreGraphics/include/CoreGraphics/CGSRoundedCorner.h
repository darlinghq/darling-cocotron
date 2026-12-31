/* Copyright (C) 2026 Lubos Dolezel */
/* The pixels of a rounded window corner.
 *
 * What the window system cuts from a window's corners and the outline drawn along them have to follow the same steps,
 * or the outline is cut away in places or runs beside the edge. */
#ifndef CGS_ROUNDED_CORNER_H
#define CGS_ROUNDED_CORNER_H

#include <math.h>

/* How many pixels of a row lie outside a corner of the given radius; row 0 is the outermost. A pixel belongs to the
 * window when its centre is within the corner's circle. */
static inline int CGSRoundedCornerInset(int radius, int row) {
    if (radius <= 0 || row < 0 || row >= radius)
        return 0;
    double dy = radius - (row + 0.5);
    int inset = (int) ceil(radius - sqrt((double) radius * radius - dy * dy) - 0.5);
    return inset < 0 ? 0 : inset;
}

/* How many pixels of the row, from its inset on, belong to an outline one pixel wide: those below a pixel that is
 * outside, so that the outline is connected, by corners at least, and nowhere two pixels thick. */
static inline int CGSRoundedCornerOutlineLength(int radius, int row) {
    int inset = CGSRoundedCornerInset(radius, row);
    int above = row > 0 ? CGSRoundedCornerInset(radius, row - 1) : radius;
    return above - inset > 1 ? above - inset : 1;
}

#endif
