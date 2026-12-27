// Copyright (C) 2026 Lubos Dolezel
//
// -closePath moves to the start of the subpath, and what that means for the other parts of NSBezierPath. The expected
// elements were observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

// The elements as "M1,2 L5,2 Z M1,2"
static void expectPath(int line, NSBezierPath *path, NSString *expected)
{
    NSMutableString *got = [NSMutableString string];
    for (NSInteger i = 0; i < [path elementCount]; i++) {
        NSPoint p[3] = {{0}};
        NSBezierPathElement type = [path elementAtIndex: i associatedPoints: p];
        if (i > 0)
            [got appendString: @" "];
        if (type == NSCurveToBezierPathElement)
            [got appendFormat: @"C%g,%g,%g,%g,%g,%g", p[0].x, p[0].y, p[1].x, p[1].y, p[2].x, p[2].y];
        else if (type == NSClosePathBezierPathElement)
            [got appendString: @"Z"];
        else
            [got appendFormat: @"%c%g,%g", type == NSMoveToBezierPathElement ? 'M' : 'L', p[0].x, p[0].y];
    }
    if (![got isEqual: expected]) {
        printf("FAIL line %d: %s, expected %s\n", line, [got UTF8String], [expected UTF8String]);
        failures++;
    }
}
#define EXPECT_PATH(path, expected) expectPath(__LINE__, path, expected)
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

static NSBezierPath *triangle(void)
{
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint: NSMakePoint(1, 2)];
    [p lineToPoint: NSMakePoint(5, 2)];
    [p lineToPoint: NSMakePoint(5, 8)];
    [p closePath];
    return p;
}

static CGFloat alphaAt(BOOL close, NSInteger x, NSInteger y)
{
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 40 pixelsHigh: 40
        bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
        bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p setLineWidth: 6];
    [p setLineCapStyle: NSRoundLineCapStyle];
    [p moveToPoint: NSMakePoint(10, 10)];
    [p lineToPoint: NSMakePoint(30, 10)];
    if (close)
        [p closePath];
    else
        [p moveToPoint: NSMakePoint(35, 35)];
    [[NSColor blackColor] set];
    [p stroke];
    [NSGraphicsContext restoreGraphicsState];
    return [[rep colorAtX: x y: 40 - y] alphaComponent];
}

int main(void)
{
    @autoreleasepool {
        NSBezierPath *p = triangle();
        EXPECT_PATH(p, @"M1,2 L5,2 L5,8 Z M1,2");
        EXPECT([p currentPoint].x == 1 && [p currentPoint].y == 2);
        EXPECT(NSEqualRects([p bounds], NSMakeRect(1, 2, 4, 6)));
        [p lineToPoint: NSMakePoint(20, 20)];
        EXPECT_PATH(p, @"M1,2 L5,2 L5,8 Z M1,2 L20,20");

        p = [NSBezierPath bezierPath];
        [p moveToPoint: NSMakePoint(1, 2)];
        [p lineToPoint: NSMakePoint(5, 2)];
        [p closePath];
        [p closePath];
        EXPECT_PATH(p, @"M1,2 L5,2 Z M1,2 Z M1,2");
        [p moveToPoint: NSMakePoint(9, 9)];
        EXPECT_PATH(p, @"M1,2 L5,2 Z M1,2 Z M9,9");
        [p moveToPoint: NSMakePoint(7, 7)];
        EXPECT_PATH(p, @"M1,2 L5,2 Z M1,2 Z M7,7");
        EXPECT(NSEqualRects([p bounds], NSMakeRect(1, 2, 6, 5)));

        p = [NSBezierPath bezierPath];
        [p closePath];
        EXPECT_PATH(p, @"M0,0");

        p = [NSBezierPath bezierPath];
        [p moveToPoint: NSMakePoint(2, 2)];
        [p lineToPoint: NSMakePoint(8, 2)];
        [p closePath];
        [p relativeLineToPoint: NSMakePoint(0, 5)];
        EXPECT_PATH(p, @"M2,2 L8,2 Z M2,2 L2,7");

        NSBezierPath *rect = [NSBezierPath bezierPathWithRect: NSMakeRect(0, 0, 10, 20)];
        EXPECT_PATH(rect, @"M0,0 L10,0 L10,20 L0,20 Z");
        EXPECT([rect currentPoint].x == 0 && [rect currentPoint].y == 0);
        p = [NSBezierPath bezierPath];
        [p appendBezierPath: rect];
        EXPECT_PATH(p, @"M0,0 L10,0 L10,20 L0,20 Z M0,0");
        EXPECT_PATH([rect bezierPathByReversingPath], @"M0,0 L0,20 L10,20 L10,0 Z M0,0");
        EXPECT_PATH([rect bezierPathByFlatteningPath], @"M0,0 L10,0 L10,20 L0,20 Z M0,0");

        NSAffineTransform *move = [NSAffineTransform transform];
        [move translateXBy: 1 yBy: 1];
        p = triangle();
        [p transformUsingAffineTransform: move];
        EXPECT_PATH(p, @"M2,3 L6,3 L6,9 Z M2,3");

        p = [NSBezierPath bezierPath];
        [p moveToPoint: NSMakePoint(1, 1)];
        [p lineToPoint: NSMakePoint(5, 1)];
        [p lineToPoint: NSMakePoint(5, 5)];
        EXPECT_PATH([p bezierPathByReversingPath], @"M5,5 L5,1 L1,1");
        [p closePath];
        EXPECT_PATH([p bezierPathByReversingPath], @"M1,1 L5,5 L5,1 Z M1,1");
        [p lineToPoint: NSMakePoint(9, 9)];
        [p moveToPoint: NSMakePoint(20, 20)];
        [p curveToPoint: NSMakePoint(30, 30)
          controlPoint1: NSMakePoint(21, 22)
          controlPoint2: NSMakePoint(23, 24)];
        EXPECT_PATH([p bezierPathByReversingPath],
                    @"M1,1 L5,5 L5,1 Z M9,9 L1,1 M30,30 C23,24,21,22,20,20");

        p = [NSBezierPath bezierPath];
        [p moveToPoint: NSMakePoint(1, 1)];
        [p curveToPoint: NSMakePoint(5, 5) controlPoint1: NSMakePoint(2, 1) controlPoint2: NSMakePoint(5, 3)];
        [p closePath];
        EXPECT_PATH([p bezierPathByReversingPath], @"M1,1 L5,5 C5,3,2,1,1,1 Z M1,1");

        p = [NSBezierPath bezierPath];
        [p moveToPoint: NSMakePoint(1, 1)];
        EXPECT_PATH([p bezierPathByReversingPath], @"M1,1");

        // the move after a closed subpath draws nothing of its own
        for (int close = 0; close < 2; close++) {
            EXPECT(alphaAt(close, 35, 35) == 0);
            EXPECT(alphaAt(close, 10, 10) == 1);
            EXPECT(alphaAt(close, 20, 10) == 1);
        }
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
