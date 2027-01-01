// Copyright (C) 2026 Lubos Dolezel
//
// Host test for CoreGraphics/X11.backend/X11AlphaShape.h: the outline of a window's pixels holds every pixel that
// has any alpha and no transparent one, rows with the same runs share one band, and the outline set as a window's
// bounding region cuts the transparent pixels out of the window. Use tests/x11-alpha-shape.sh, which runs it on its
// own Xvfb.
// Build: cc x11-alpha-shape.c -lX11 -lXext
#include "../CoreGraphics/X11.backend/X11AlphaShape.h"
#include <stdio.h>
#include <string.h>

static int failures, checks;

#define CHECK(condition, ...)                                                                               \
    do {                                                                                                    \
        checks++;                                                                                           \
        if (!(condition)) {                                                                                 \
            failures++;                                                                                     \
            printf("FAIL %s:%d: ", __FILE__, __LINE__);                                                     \
            printf(__VA_ARGS__);                                                                            \
            printf("\n");                                                                                   \
        }                                                                                                   \
    } while (0)

enum { W = 100, H = 60, ROW = W * 4 + 8 };
static uint8_t pixels[H * ROW];

static void fill(int x, int y, int w, int h, uint8_t alpha) {
    for (int j = y; j < y + h; j++)
        for (int i = x; i < x + w; i++)
            pixels[j * ROW + i * 4 + 3] = alpha;
}

static bool inRects(const XRectangle *rects, size_t count, int x, int y) {
    for (size_t i = 0; i < count; i++)
        if (x >= rects[i].x && x < rects[i].x + rects[i].width && y >= rects[i].y && y < rects[i].y + rects[i].height)
            return true;
    return false;
}

/* Every pixel is in the outline exactly when it has alpha. */
static bool outlineMatches(const XRectangle *rects, size_t count) {
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            if (inRects(rects, count, x, y) != (pixels[y * ROW + x * 4 + 3] != 0))
                return false;
    return true;
}

/* Whether the pixel is part of the window's bounding region. */
static bool inRegion(Display *display, Window window, int x, int y) {
    int count = 0, ordering;
    XRectangle *rectangles = XShapeGetRectangles(display, window, ShapeBounding, &count, &ordering);
    bool inside = inRects(rectangles, (size_t) (count > 0 ? count : 0), x, y);
    if (rectangles)
        XFree(rectangles);
    return inside;
}

int main(void) {
    size_t count = 99;
    XRectangle *rects;

    rects = X11AlphaOutlineCreate(pixels, ROW, W, H, &count);
    CHECK(rects != NULL && count == 0, "a transparent window has an empty outline (%zu rectangles)", count);
    free(rects);

    fill(0, 0, W, H, 255);
    rects = X11AlphaOutlineCreate(pixels, ROW, W, H, &count);
    CHECK(rects != NULL && count == 1 && rects[0].x == 0 && rects[0].y == 0 && rects[0].width == W && rects[0].height == H,
          "an opaque window is one rectangle (%zu)", count);
    free(rects);

    /* A square and, beside it, a taller bar of faint alpha; a single pixel below them. */
    memset(pixels, 0, sizeof pixels);
    fill(10, 5, 20, 10, 255);
    fill(50, 5, 5, 30, 1);
    fill(70, 50, 1, 1, 128);
    rects = X11AlphaOutlineCreate(pixels, ROW, W, H, &count);
    CHECK(rects != NULL, "outline made");
    CHECK(outlineMatches(rects, count), "the outline holds exactly the pixels with alpha");
    CHECK(count == 4, "rows with the same runs share a band: %zu rectangles, 4 expected", count);
    for (size_t i = 1; i < count; i++)
        CHECK(rects[i].y > rects[i - 1].y || (rects[i].y == rects[i - 1].y && rects[i].height == rects[i - 1].height &&
                                              rects[i].x > rects[i - 1].x),
              "rectangle %zu is in YX band order", i);
    free(rects);

    CHECK(X11AlphaOutlineCreate(pixels, W * 4 - 1, W, H, &count) == NULL, "rows shorter than the width are refused");
    CHECK(X11AlphaOutlineCreate(pixels, ROW, 0, H, &count) == NULL, "an empty size is refused");

    Display *display = XOpenDisplay(NULL);
    if (!display) {
        printf("no X display: run through tests/x11-alpha-shape.sh\n");
        return 2;
    }
    Window window = XCreateSimpleWindow(display, DefaultRootWindow(display), 0, 0, W, H, 0, 0, 0);
    XMapWindow(display, window);
    XSync(display, False);
    rects = X11AlphaOutlineCreate(pixels, ROW, W, H, &count);
    XShapeCombineRectangles(display, window, ShapeBounding, 0, 0, rects, (int) count, ShapeSet, YXBanded);
    free(rects);
    XSync(display, False);
    CHECK(inRegion(display, window, 10, 5) && inRegion(display, window, 29, 14), "the square is in the window");
    CHECK(inRegion(display, window, 52, 34), "the faint bar is in the window");
    CHECK(inRegion(display, window, 70, 50), "the single pixel is in the window");
    CHECK(!inRegion(display, window, 0, 0) && !inRegion(display, window, 40, 10) && !inRegion(display, window, 99, 59),
          "the transparent pixels are cut out");

    printf("%s: %d checks, %d failures\n", failures ? "FAIL" : "PASS", checks, failures);
    return failures ? 1 : 0;
}
