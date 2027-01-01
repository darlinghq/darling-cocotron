// Copyright (C) 2026 Lubos Dolezel
//
// Glyphs follow the text matrix and the current transform: when the two together
// mirror the text (a flip of the text matrix in a plain context, a flipped
// transform with the text matrix left alone), the glyphs are drawn mirrored
// about their baseline, and when they cancel (both flipped) the text is upright.
// An x mirror reverses the glyph left to right. The same holds for text drawn
// through AppKit in a flipped image when the caller adds its own flip.
// Each case draws "F" (asymmetric in both directions) with its baseline on
// the middle row of the bitmap, so a mirrored rendering is the upright one
// reflected about that row (or column).
#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define W 80
#define H 80
#define BASE 40

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

typedef struct {
    long rows[H]; // darkness summed along each row, row 0 at the top of the bitmap
    long columns[W];
    long total;
} Ink;

static void measure(CGContextRef g, Ink *ink) {
    memset(ink, 0, sizeof(*ink));
    const uint8_t *data = CGBitmapContextGetData(g);
    size_t stride = CGBitmapContextGetBytesPerRow(g);
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            // A grey bitmap context: darkness is the inverse of the value.
            long dark = 255 - data[y * stride + x];
            ink->rows[y] += dark;
            ink->columns[x] += dark;
            ink->total += dark;
        }
}

// The context is a one-component grey bitmap, white background, black text.
static CGContextRef newContext(void) {
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef g = CGBitmapContextCreate(NULL, W, H, 8, 0, gray, kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    CGContextSetGrayFillColor(g, 1, 1);
    CGContextFillRect(g, CGRectMake(0, 0, W, H));
    CGContextSetGrayFillColor(g, 0, 1);
    return g;
}

static void drawF(CGContextRef g, BOOL flipCTMy, BOOL flipTextY, BOOL flipCTMx, Ink *ink) {
    CTFontRef font = CTFontCreateWithName(CFSTR("Helvetica"), 40, NULL);
    UniChar ch = 'F';
    CGGlyph glyph = 0;
    CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1);
    CGContextSaveGState(g);
    if (flipCTMy) {
        CGContextTranslateCTM(g, 0, H);
        CGContextScaleCTM(g, 1, -1);
    }
    if (flipCTMx) {
        CGContextTranslateCTM(g, W, 0);
        CGContextScaleCTM(g, -1, 1);
    }
    CGContextSetFont(g, CTFontCopyGraphicsFont(font, NULL));
    CGContextSetFontSize(g, 40);
    CGContextSetTextMatrix(g, flipTextY ? CGAffineTransformMake(1, 0, 0, -1, 0, 0) : CGAffineTransformIdentity);
    // The baseline is the middle row and the glyph starts a third in.
    CGContextSetTextPosition(g, 26, BASE);
    CGContextShowGlyphs(g, &glyph, 1);
    CGContextRestoreGState(g);
    measure(g, ink);
    CFRelease(font);
}

static BOOL near(long a, long b) {
    long diff = labs(a - b);
    return diff <= 40 + (labs(a) + labs(b)) / 20;
}

// b is a reflected about row BASE (rows above BASE swap with rows below it).
static BOOL rowsMirrored(const Ink *a, const Ink *b) {
    for (int k = 0; k < BASE; k++)
        if (!near(a->rows[BASE - 1 - k], b->rows[BASE + k]) || !near(a->rows[BASE + k], b->rows[BASE - 1 - k]))
            return NO;
    return YES;
}
static BOOL rowsEqual(const Ink *a, const Ink *b) {
    for (int y = 0; y < H; y++)
        if (!near(a->rows[y], b->rows[y]))
            return NO;
    return YES;
}
static BOOL columnsReversed(const Ink *a, const Ink *b) {
    for (int x = 0; x < W; x++)
        if (!near(a->columns[x], b->columns[W - 1 - x]))
            return NO;
    return YES;
}

static void appKitRows(BOOL imageFlipped, BOOL userFlip, Ink *ink) {
    NSImage *image = [[NSImage alloc] initWithSize: NSMakeSize(W, H)];
    [image setFlipped: imageFlipped];
    [image lockFocus];
    [[NSColor whiteColor] set];
    NSRectFill(NSMakeRect(0, 0, W, H));
    NSGraphicsContext *context = [NSGraphicsContext currentContext];
    [context saveGraphicsState];
    if (userFlip) {
        NSAffineTransform *t = [NSAffineTransform transform];
        [t translateXBy: 0 yBy: H];
        [t scaleXBy: 1 yBy: -1];
        [t concat];
    }
    NSDictionary *attributes = @{NSFontAttributeName: [NSFont fontWithName: @"Helvetica" size: 40],
                                 NSForegroundColorAttributeName: [NSColor blackColor]};
    [@"F" drawAtPoint: NSMakePoint(26, 10) withAttributes: attributes];
    [context restoreGraphicsState];
    [image unlockFocus];

    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef g = CGBitmapContextCreate(NULL, W, H, 8, 0, gray, kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    CGContextSetGrayFillColor(g, 1, 1);
    CGContextFillRect(g, CGRectMake(0, 0, W, H));
    NSGraphicsContext *target = [NSGraphicsContext graphicsContextWithGraphicsPort: g flipped: NO];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: target];
    [image drawAtPoint: NSZeroPoint fromRect: NSMakeRect(0, 0, W, H) operation: NSCompositingOperationSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    measure(g, ink);
    CGContextRelease(g);
    [image release];
}

// Row of the first and of the last inked row.
static void extent(const Ink *ink, int *first, int *last) {
    *first = -1;
    *last = -1;
    for (int y = 0; y < H; y++)
        if (ink->rows[y] > 255) {
            if (*first < 0)
                *first = y;
            *last = y;
        }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Ink upright, bothFlipped, ctmFlipped, textFlipped, xMirrored;
        CGContextRef g;
        g = newContext(); drawF(g, NO, NO, NO, &upright); CGContextRelease(g);
        g = newContext(); drawF(g, YES, YES, NO, &bothFlipped); CGContextRelease(g);
        g = newContext(); drawF(g, YES, NO, NO, &ctmFlipped); CGContextRelease(g);
        g = newContext(); drawF(g, NO, YES, NO, &textFlipped); CGContextRelease(g);
        g = newContext(); drawF(g, NO, NO, YES, &xMirrored); CGContextRelease(g);

        CHECK(upright.total > 2000, "the glyph is drawn (ink %ld)", upright.total);
        int first, last;
        extent(&upright, &first, &last);
        CHECK(last <= BASE && first < BASE - 10, "upright glyph stands on the baseline: rows %d..%d", first, last);

        CHECK(rowsEqual(&upright, &bothFlipped), "flipped transform and flipped text matrix draw upright text");
        CHECK(rowsMirrored(&upright, &ctmFlipped), "a flipped transform alone mirrors the glyph about its baseline");
        CHECK(rowsMirrored(&upright, &textFlipped), "a flipped text matrix alone mirrors the glyph about its baseline");
        CHECK(!rowsEqual(&upright, &ctmFlipped), "mirrored text differs from upright text");
        CHECK(columnsReversed(&upright, &xMirrored), "an x mirror reverses the glyph left to right");
        CHECK(rowsEqual(&upright, &xMirrored), "an x mirror leaves the rows alone");

        // Through AppKit: a flipped image draws upright text, and the caller's own
        // flip on top mirrors it (the image is composited with its orientation).
        Ink plain, flippedImage, flippedImageUserFlip, plainUserFlip;
        appKitRows(NO, NO, &plain);
        appKitRows(YES, NO, &flippedImage);
        appKitRows(NO, YES, &plainUserFlip);
        appKitRows(YES, YES, &flippedImageUserFlip);
        int pf, pl, ff, fl, uf, ul;
        extent(&plain, &pf, &pl);
        extent(&flippedImage, &ff, &fl);
        extent(&plainUserFlip, &uf, &ul);
        CHECK(pf >= 0 && ff >= 0 && uf >= 0, "AppKit text is drawn");
        // Upright text has its long top bar first (more ink in its first rows than its last);
        // mirrored text has the long bar last.
        CHECK(plain.rows[pf + 1] > plain.rows[pl - 1] * 2, "AppKit text in an image is upright");
        CHECK(flippedImage.rows[ff + 1] > flippedImage.rows[fl - 1] * 2, "AppKit text in a flipped image is upright");
        CHECK(plainUserFlip.rows[ul - 1] > plainUserFlip.rows[uf + 1] * 2, "AppKit text under the caller's flip is mirrored");
        int xf, xl;
        extent(&flippedImageUserFlip, &xf, &xl);
        CHECK(xf >= 0 && flippedImageUserFlip.rows[xl - 1] > flippedImageUserFlip.rows[xf + 1] * 2,
              "AppKit text in a flipped image under the caller's flip is mirrored");

        if (failures == 0)
            puts("PASS: glyphs honour the text matrix and the current transform");
        return failures != 0;
    }
}
