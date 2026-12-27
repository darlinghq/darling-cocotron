// Copyright (C) 2026 Lubos Dolezel
//
// NSBezierPath and CGPath in both directions, and the elements of an oval. Observed on macOS 26.7.3.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

static NSString *elements(NSBezierPath *path)
{
    NSMutableString *got = [NSMutableString string];
    for (NSInteger i = 0; i < [path elementCount]; i++) {
        NSPoint p[3] = {{0}};
        NSBezierPathElement type = [path elementAtIndex: i associatedPoints: p];
        [got appendFormat: @"%d:%.3f,%.3f", (int) type, p[0].x, p[0].y];
        if (type == NSCurveToBezierPathElement)
            [got appendFormat: @",%.3f,%.3f,%.3f,%.3f", p[1].x, p[1].y, p[2].x, p[2].y];
        [got appendString: @" "];
    }
    return got;
}

static void describe(void *info, const CGPathElement *element)
{
    NSMutableString *got = info;
    int count = element->type == kCGPathElementCloseSubpath ? 0 :
                element->type == kCGPathElementAddCurveToPoint ? 3 :
                element->type == kCGPathElementAddQuadCurveToPoint ? 2 : 1;
    [got appendFormat: @"%d", (int) element->type];
    for (int i = 0; i < count; i++)
        [got appendFormat: @":%g,%g", element->points[i].x, element->points[i].y];
    [got appendString: @" "];
}

static NSString *cgElements(CGPathRef path)
{
    NSMutableString *got = [NSMutableString string];
    CGPathApply(path, got, describe);
    return got;
}

#define EXPECT_STRING(value, expected) do { NSString *v = (value); if (![v isEqual: (expected)]) { \
    printf("FAIL line %d: %s\n", __LINE__, [v UTF8String]); failures++; } } while (0)

int main(void)
{
    @autoreleasepool {
        NSBezierPath *oval = [NSBezierPath bezierPathWithOvalInRect: NSMakeRect(0, 0, 10, 20)];
        EXPECT_STRING(elements(oval),
            @"0:8.536,2.929 "
            @"2:10.488,6.834,10.488,13.166,8.536,17.071 "
            @"2:6.583,20.976,3.417,20.976,1.464,17.071 "
            @"2:-0.488,13.166,-0.488,6.834,1.464,2.929 "
            @"2:3.417,-0.976,6.583,-0.976,8.536,2.929 ");

        NSBezierPath *path = [NSBezierPath bezierPath];
        EXPECT([path CGPath] != NULL && CGPathIsEmpty([path CGPath]));
        [path moveToPoint: NSMakePoint(1, 2)];
        [path lineToPoint: NSMakePoint(5, 2)];
        [path curveToPoint: NSMakePoint(9, 9) controlPoint1: NSMakePoint(6, 3) controlPoint2: NSMakePoint(7, 4)];
        EXPECT_STRING(cgElements([path CGPath]), @"0:1,2 1:5,2 3:6,3:7,4:9,9 ");
        [path closePath];
        EXPECT_STRING(cgElements([path CGPath]), @"0:1,2 1:5,2 3:6,3:7,4:9,9 4 0:1,2 ");
        EXPECT_STRING(cgElements([[NSBezierPath bezierPathWithRect: NSMakeRect(0, 0, 10, 20)] CGPath]),
            @"0:0,0 1:10,0 1:10,20 1:0,20 4 ");

        CGMutablePathRef cg = CGPathCreateMutable();
        CGPathMoveToPoint(cg, NULL, 1, 1);
        CGPathAddLineToPoint(cg, NULL, 5, 1);
        CGPathCloseSubpath(cg);
        CGPathAddLineToPoint(cg, NULL, 9, 9);
        CGPathMoveToPoint(cg, NULL, 2, 2);
        CGPathMoveToPoint(cg, NULL, 3, 3);
        NSString *expected = @"0:1.000,1.000 1:5.000,1.000 3:1.000,1.000 1:9.000,9.000 0:3.000,3.000 ";
        EXPECT_STRING(elements([NSBezierPath bezierPathWithCGPath: cg]), expected);
        [path setCGPath: cg];
        EXPECT_STRING(elements(path), expected);
        CGPathRelease(cg);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
