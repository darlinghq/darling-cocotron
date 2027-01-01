/* Copyright (C) 2026 Lubos Dolezel */
/* The outline of a window that has no frame of its own. */
#import <CoreGraphics/CGSRoundedCorner.h>
#import <Onyx2D/O2Context.h>
#include <math.h>

/* Draws a line one device pixel wide along the edge of a window of the given size, in the fill colour of the context.
 * The corners follow the same steps as those the window system cuts (CGSRoundedCornerInset), so the line is one pixel
 * wide there too. Only whole pixels are filled: drawing the outline again on the same backing changes nothing. With
 * clearsOutside what is outside of the corners is made transparent, for a window whose content has soft edges there,
 * which would show beside the line. The coordinates are points, with the given number of pixels to each. */
static inline void NSDrawWindowOutline(O2ContextRef context, CGSize size, CGFloat scale, CGFloat cornerRadius, BOOL clearsOutside) {
    CGFloat pixel = 1.0 / (scale > 0 ? scale : 1);
    CGFloat width = size.width, height = size.height;
    int rows = (int) round(cornerRadius / pixel);
    CGFloat corner = rows * pixel;

    O2ContextFillRect(context, O2RectMake(corner, 0, width - 2 * corner, pixel));
    O2ContextFillRect(context, O2RectMake(corner, height - pixel, width - 2 * corner, pixel));
    O2ContextFillRect(context, O2RectMake(0, corner, pixel, height - 2 * corner));
    O2ContextFillRect(context, O2RectMake(width - pixel, corner, pixel, height - 2 * corner));
    for (int row = 0; row < rows; row++) {
        CGFloat inset = CGSRoundedCornerInset(rows, row) * pixel;
        CGFloat length = MIN(CGSRoundedCornerOutlineLength(rows, row) * pixel, corner - inset);
        CGFloat edges[2] = {row * pixel, height - (row + 1) * pixel};

        for (int edge = 0; edge < 2; edge++) {
            if (clearsOutside && inset > 0) {
                O2ContextClearRect(context, O2RectMake(0, edges[edge], inset, pixel));
                O2ContextClearRect(context, O2RectMake(width - inset, edges[edge], inset, pixel));
            }
            O2ContextFillRect(context, O2RectMake(inset, edges[edge], length, pixel));
            O2ContextFillRect(context, O2RectMake(width - inset - length, edges[edge], length, pixel));
        }
    }
}
