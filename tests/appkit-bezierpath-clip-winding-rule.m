// Copyright (C) 2026 Lubos Dolezel
//
// -[NSBezierPath addClip] and -setClip clip to the area the path encloses by its winding rule, as -fill fills it.
// A path of a 100x100 square with a 50x50 square in its middle (both drawn in the same direction) encloses the middle
// with the non-zero rule and leaves it out with the even-odd rule. The test clips a bitmap context to the path with
// each rule and each method, fills everything black and reads the middle and a corner: with the even-odd rule the
// middle stays transparent. A program draws a frame around an area this way (fill through an even-odd clip) and must
// not cover the area itself. Runs on macOS too (passes on macOS 26.7.3). Exits 1 on a failure.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    failures += !ok;
}

static NSUInteger alphaAt(NSBitmapImageRep *rep, int x, int y)
{
    NSUInteger pixel[4] = {0, 0, 0, 0};
    [rep getPixel: pixel atX: x y: y];
    return pixel[3];
}

static void run(NSWindingRule rule, BOOL replace)
{
    NSString *label = [NSString stringWithFormat: @"%@ with the %@ rule", replace ? @"setClip" : @"addClip",
                                                  rule == NSEvenOddWindingRule ? @"even-odd" : @"non-zero"];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 100 pixelsHigh: 100
                                                                 bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES
                                                                      isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
                                                                   bytesPerRow: 0 bitsPerPixel: 0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    NSBezierPath *path = [NSBezierPath bezierPathWithRect: NSMakeRect(0, 0, 100, 100)];
    [path appendBezierPathWithRect: NSMakeRect(25, 25, 50, 50)];
    [path setWindingRule: rule];
    if (replace)
        [path setClip];
    else
        [path addClip];
    [[NSColor blackColor] set];
    NSRectFill(NSMakeRect(0, 0, 100, 100));
    [NSGraphicsContext restoreGraphicsState];

    expect(alphaAt(rep, 5, 5) == 255, [NSString stringWithFormat: @"%@: the frame is filled", label]);
    NSUInteger middle = alphaAt(rep, 50, 50);
    if (rule == NSEvenOddWindingRule)
        expect(middle == 0, [NSString stringWithFormat: @"%@: the middle is clipped out (alpha %lu)", label,
                                                        (unsigned long) middle]);
    else
        expect(middle == 255, [NSString stringWithFormat: @"%@: the middle is filled (alpha %lu)", label,
                                                          (unsigned long) middle]);
    [rep release];
}

int main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        run(NSNonZeroWindingRule, NO);
        run(NSEvenOddWindingRule, NO);
        run(NSNonZeroWindingRule, YES);
        run(NSEvenOddWindingRule, YES);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
