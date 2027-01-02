// Copyright (C) 2027 Darling contributors
//
// -[NSGraphicsContext shouldAntialias], colorRenderingIntent and patternPhase are part of the graphics state: they come
// back when the state is restored. They are the values of the CGContext, also when its own functions set them, and two
// contexts for one CGContext read the same. Code that reads antialiasing to put it back later would otherwise turn it
// off for what is drawn next. Passes on macOS 26.7.3 (arm64). Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static uint8_t pixels[8 * 8 * 4];

// The left edge of the rectangle is in the middle of a pixel, which is half covered only when edges are smoothed.
static BOOL edgeIsSmooth(CGContextRef port) {
    CGContextClearRect(port, CGRectMake(0, 0, 8, 8));
    CGContextSetRGBFillColor(port, 1, 0, 0, 1);
    CGContextFillRect(port, CGRectMake(2.5, 0, 4, 8));
    CGContextFlush(port);
    uint8_t alpha = pixels[4 * (8 * 4 + 2) + 3];
    return alpha > 60 && alpha < 200;
}

static void setAll(NSGraphicsContext *context) {
    [context setShouldAntialias: NO];
    [context setColorRenderingIntent: NSColorRenderingIntentSaturation];
    [context setPatternPhase: NSMakePoint(3, 4)];
}

static void expectStart(NSGraphicsContext *context, NSColorRenderingIntent intent, const char *when) {
    char what[100];
    snprintf(what, sizeof what, "antialiasing is back after %s", when);
    expect([context shouldAntialias], what);
    snprintf(what, sizeof what, "the rendering intent is back after %s", when);
    expect([context colorRenderingIntent] == intent, what);
    snprintf(what, sizeof what, "the pattern phase is back after %s", when);
    expect(NSEqualPoints([context patternPhase], NSZeroPoint), what);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGContextRef port = CGBitmapContextCreate(pixels, 8, 8, 8, 8 * 4, rgb, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(rgb);
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithCGContext: port flipped: NO];
        NSColorRenderingIntent intent = [context colorRenderingIntent];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];

        expect([context shouldAntialias] && NSEqualPoints([context patternPhase], NSZeroPoint), "the values at the start");

        [context saveGraphicsState];
        setAll(context);
        expect(![context shouldAntialias] && [context colorRenderingIntent] == NSColorRenderingIntentSaturation &&
                       NSEqualPoints([context patternPhase], NSMakePoint(3, 4)),
               "values that were set are read");
        [context restoreGraphicsState];
        expectStart(context, intent, "-restoreGraphicsState");

        BOOL antialias = [context shouldAntialias];
        [context setShouldAntialias: NO];
        expect(!edgeIsSmooth(port), "without antialiasing an edge is hard");
        [context setShouldAntialias: antialias];
        expect(edgeIsSmooth(port), "with the value that was read before it is smooth again");
        [context setShouldAntialias: YES];

        [NSGraphicsContext saveGraphicsState];
        setAll(context);
        [NSGraphicsContext restoreGraphicsState];
        expectStart(context, intent, "+restoreGraphicsState");

        NSGraphicsContext *other = [NSGraphicsContext graphicsContextWithCGContext: port flipped: YES];
        CGContextSaveGState(port);
        CGContextSetShouldAntialias(port, false);
        CGContextSetRenderingIntent(port, kCGRenderingIntentPerceptual);
        CGContextSetPatternPhase(port, CGSizeMake(5, 6));
        expect(![context shouldAntialias] && ![other shouldAntialias], "antialiasing of the CGContext is read");
        expect([context colorRenderingIntent] == NSColorRenderingIntentPerceptual &&
                       [other colorRenderingIntent] == NSColorRenderingIntentPerceptual,
               "the rendering intent of the CGContext is read");
        expect(NSEqualPoints([context patternPhase], NSMakePoint(5, 6)) &&
                       NSEqualPoints([other patternPhase], NSMakePoint(5, 6)),
               "the pattern phase of the CGContext is read");
        CGContextRestoreGState(port);
        expectStart(context, intent, "CGContextRestoreGState()");

        [NSGraphicsContext restoreGraphicsState];
        CGContextRelease(port);
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures != 0;
}
