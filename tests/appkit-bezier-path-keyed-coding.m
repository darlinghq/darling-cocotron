// Copyright (C) 2026 Lubos Dolezel
//
// NSBezierPath in a keyed archive: the path and its attributes survive, and the segment data is the one macOS 26.7.3
// writes (the format is not documented).
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define EXPECT(cond) do { if (!(cond)) { printf("FAIL line %d\n", __LINE__); failures++; } } while (0)

static NSDictionary *archivedObject(NSBezierPath *path)
{
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: path];
    NSDictionary *archive = [NSPropertyListSerialization propertyListWithData: data options: 0 format: NULL
                                                                        error: NULL];
    return [[archive objectForKey: @"$objects"] objectAtIndex: 1];
}

int main(void)
{
    @autoreleasepool {
        NSBezierPath *path = [NSBezierPath bezierPath];
        NSDictionary *archived = archivedObject(path);
        EXPECT([archived objectForKey: @"NSSegments"] == nil);
        EXPECT([archived objectForKey: @"NSLineWidth"] == nil);

        [path moveToPoint: NSMakePoint(1, 2)];
        [path lineToPoint: NSMakePoint(3.5, 4)];
        [path curveToPoint: NSMakePoint(9, 10) controlPoint1: NSMakePoint(5, 6) controlPoint2: NSMakePoint(7, 8)];
        [path closePath];
        [path setLineWidth: 2.5];
        [path setWindingRule: NSEvenOddWindingRule];
        [path setLineCapStyle: NSSquareLineCapStyle];
        [path setLineJoinStyle: NSRoundLineJoinStyle];
        [path setMiterLimit: 4];
        [path setFlatness: 0.25];
        CGFloat dash[] = {3, 1.5};
        [path setLineDash: dash count: 2 phase: 0.5];

        static const unsigned char expected[] = {
            0, 0x3f, 0x80, 0, 0, 0x40, 0, 0, 0,
            1, 0x40, 0x60, 0, 0, 0x40, 0x80, 0, 0,
            2, 0x40, 0xa0, 0, 0, 0x40, 0xc0, 0, 0,
            2, 0x40, 0xe0, 0, 0, 0x41, 0, 0, 0,
            2, 0x41, 0x10, 0, 0, 0x41, 0x20, 0, 0,
            3, 0x3f, 0x80, 0, 0, 0x40, 0, 0, 0,
            0, 0x3f, 0x80, 0, 0, 0x40, 0, 0, 0,
        };
        static const unsigned char expectedDashes[] = {0x40, 0x40, 0, 0, 0x3f, 0xc0, 0, 0};
        archived = archivedObject(path);
        // The last group is the move that closePath adds on macOS; the archive format does not depend on it
        NSData *segments = [archived objectForKey: @"NSSegments"];
        EXPECT([segments length] == 9 * [path elementCount] + 18);
        EXPECT([segments length] <= sizeof(expected) &&
               memcmp([segments bytes], expected, [segments length]) == 0);
        EXPECT([[archived objectForKey: @"NSDashPatterns"] isEqual: [NSData dataWithBytes: expectedDashes
                                                                                   length: sizeof(expectedDashes)]]);
        EXPECT([[archived objectForKey: @"NSDashPhase"] doubleValue] == 0.5);
        EXPECT([[archived objectForKey: @"NSLineWidth"] doubleValue] == 2.5);

        NSBezierPath *copy = [NSKeyedUnarchiver unarchiveObjectWithData:
            [NSKeyedArchiver archivedDataWithRootObject: path]];
        EXPECT([copy elementCount] == [path elementCount]);
        for (NSInteger i = 0; i < [path elementCount] && i < [copy elementCount]; i++) {
            NSPoint a[3] = {{0}}, b[3] = {{0}};
            EXPECT([path elementAtIndex: i associatedPoints: a] == [copy elementAtIndex: i associatedPoints: b]);
            EXPECT(memcmp(a, b, sizeof(a)) == 0);
        }
        EXPECT([copy lineWidth] == 2.5);
        EXPECT([copy windingRule] == NSEvenOddWindingRule);
        EXPECT([copy lineCapStyle] == NSSquareLineCapStyle);
        EXPECT([copy lineJoinStyle] == NSRoundLineJoinStyle);
        EXPECT([copy miterLimit] == 4);
        EXPECT([copy flatness] == 0.25);
        CGFloat got[4] = {0}, phase = 0;
        NSInteger count = 4;
        [copy getLineDash: got count: &count phase: &phase];
        EXPECT(count == 2 && got[0] == 3 && got[1] == 1.5 && phase == 0.5);
    }
    printf(failures ? "FAILED\n" : "PASS\n");
    return failures != 0;
}
