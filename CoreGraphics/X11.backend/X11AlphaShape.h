/* The outline of what a window draws, for the X11 backend.
 *
 * A window that is not opaque shows what is below it where its pixels are transparent. An X11 window does that
 * only with a compositing manager, which reads its alpha channel; without one the server shows the transparent
 * pixels as black. The window can still let what is below show through where it draws nothing: its bounding region
 * (SHAPE extension) is made the outline of the pixels that have any alpha. The server then shows what is below
 * everywhere else, and gives the pointer events there to the window below.
 *
 * The pixels are 32 bits, alpha in the fourth byte (the layout of a window's backing). The outline is in bands as
 * SHAPE takes them (YXBanded): the runs of a row, merged with the rows above that have the same runs.
 *
 * Only Xlib and Xext, so tests/x11-alpha-shape.c can drive it against Xvfb. */
#ifndef X11_ALPHA_SHAPE_H
#define X11_ALPHA_SHAPE_H

#include <X11/Xlib.h>
#include <X11/extensions/shape.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

/* The outline of the pixels whose byte is not zero; the first pixel's is at bytes, and the next one's is pixelBytes after it.
 * The rectangles, malloc'd (an empty outline has none, but the array is still allocated); NULL when
 * out of memory or the size is not one a window can have. *count is their number. */
static inline XRectangle *X11MaskOutlineCreate(const uint8_t *bytes, size_t pixelBytes, size_t rowBytes, int width, int height,
                                               size_t *count) {
    if (bytes == NULL || count == NULL || width <= 0 || height <= 0 || width > 32767 || height > 32767 ||
        rowBytes < (size_t) width * pixelBytes)
        return NULL;
    size_t capacity = 64, used = 0, bandStart = 0, bandCount = 0;
    XRectangle *rects = malloc(capacity * sizeof(XRectangle));
    if (rects == NULL)
        return NULL;

    for (int y = 0; y < height; y++) {
        const uint8_t *row = bytes + (size_t) y * rowBytes;
        size_t rowStart = used;
        int x = 0;
        while (x < width) {
            while (x < width && row[(size_t) x * pixelBytes] == 0)
                x++;
            int start = x;
            while (x < width && row[(size_t) x * pixelBytes] != 0)
                x++;
            if (x == start)
                continue;
            if (used == capacity) {
                XRectangle *grown = realloc(rects, capacity * 2 * sizeof(XRectangle));
                if (grown == NULL) {
                    free(rects);
                    return NULL;
                }
                rects = grown;
                capacity *= 2;
            }
            rects[used++] = (XRectangle){(short) start, (short) y, (unsigned short) (x - start), 1};
        }

        /* A row with the same runs as the band just above makes that band one row taller. */
        size_t rowCount = used - rowStart;
        bool same = rowCount > 0 && rowCount == bandCount && rects[bandStart].y + rects[bandStart].height == y;
        for (size_t i = 0; same && i < rowCount; i++)
            same = rects[bandStart + i].x == rects[rowStart + i].x &&
                   rects[bandStart + i].width == rects[rowStart + i].width;
        if (same) {
            for (size_t i = 0; i < rowCount; i++)
                rects[bandStart + i].height++;
            used = rowStart;
        } else {
            bandStart = rowStart;
            bandCount = rowCount;
        }
    }
    *count = used;
    return rects;
}

/* The same for the alpha of a window's pixels. */
static inline XRectangle *X11AlphaOutlineCreate(const uint8_t *bytes, size_t rowBytes, int width, int height,
                                                size_t *count) {
    return X11MaskOutlineCreate(bytes != NULL ? bytes + 3 : NULL, 4, rowBytes, width, height, count);
}

#endif
