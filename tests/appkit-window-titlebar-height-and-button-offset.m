/*
 * Copyright (C) 2026 Darling Developers
 *
 * Tests the private -[NSWindow titlebarHeight] / -setTitlebarHeight: and
 * -[NSWindow standardWindowButtonGroupOffset] / -setStandardWindowButtonGroupOffset:
 * accessors.
 *
 * Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
 */
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>

@interface NSWindow (DarlingTitlebarHeightAndButtonOffsetTest)
- (CGFloat) titlebarHeight;
- (void) setTitlebarHeight: (CGFloat) height;
- (NSPoint) standardWindowButtonGroupOffset;
- (void) setStandardWindowButtonGroupOffset: (NSPoint) offset;
@end

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void)
{
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSWindow *w1 = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered
                                                    defer: YES] autorelease];
    NSWindow *w2 = [[[NSWindow alloc] initWithContentRect: NSMakeRect(120, 120, 320, 240)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered
                                                    defer: YES] autorelease];

    SEL getHeight = NSSelectorFromString(@"titlebarHeight");
    SEL setHeight = NSSelectorFromString(@"setTitlebarHeight:");
    SEL getOffset = NSSelectorFromString(@"standardWindowButtonGroupOffset");
    SEL setOffset = NSSelectorFromString(@"setStandardWindowButtonGroupOffset:");

    expect([w1 respondsToSelector: getHeight], "responds to titlebarHeight");
    expect([w1 respondsToSelector: setHeight], "responds to setTitlebarHeight:");
    expect([w1 respondsToSelector: getOffset], "responds to standardWindowButtonGroupOffset");
    expect([w1 respondsToSelector: setOffset], "responds to setStandardWindowButtonGroupOffset:");

    if ([w1 respondsToSelector: getHeight] && [w1 respondsToSelector: setHeight]) {
        expect([w1 titlebarHeight] == 0.0, "titlebarHeight defaults to 0");
        [w1 setTitlebarHeight: 38.0];
        expect([w1 titlebarHeight] == 38.0, "titlebarHeight reads back 38.0");
        expect([w2 titlebarHeight] == 0.0, "titlebarHeight is per-window");
        [w1 setTitlebarHeight: 24.5];
        expect(fabs([w1 titlebarHeight] - 24.5) < 1e-6, "titlebarHeight preserves fractional value");
        [w1 setTitlebarHeight: -10.5];
        expect(fabs([w1 titlebarHeight] - (-10.5)) < 1e-6, "titlebarHeight preserves negative value");
        [w1 setTitlebarHeight: 0.0];
        expect([w1 titlebarHeight] == 0.0, "titlebarHeight resets to 0");

        [w1 setValue: [NSNumber numberWithDouble: 42.0] forKey: @"titlebarHeight"];
        expect(fabs([[w1 valueForKey: @"titlebarHeight"] doubleValue] - 42.0) < 1e-6
               && fabs([w1 titlebarHeight] - 42.0) < 1e-6,
               "titlebarHeight KVC round-trip");
    }

    if ([w1 respondsToSelector: getOffset] && [w1 respondsToSelector: setOffset]) {
        NSPoint defPt = [w1 standardWindowButtonGroupOffset];
        expect(defPt.x == 0.0 && defPt.y == 0.0, "standardWindowButtonGroupOffset defaults to NSZeroPoint");

        [w1 setStandardWindowButtonGroupOffset: NSMakePoint(5.0, 0.0)];
        NSPoint p1 = [w1 standardWindowButtonGroupOffset];
        expect(p1.x == 5.0 && p1.y == 0.0, "standardWindowButtonGroupOffset reads back (5, 0)");

        NSPoint p2 = [w2 standardWindowButtonGroupOffset];
        expect(p2.x == 0.0 && p2.y == 0.0, "standardWindowButtonGroupOffset is per-window");

        [w1 setStandardWindowButtonGroupOffset: NSMakePoint(-3.5, 4.25)];
        NSPoint p3 = [w1 standardWindowButtonGroupOffset];
        expect(fabs(p3.x - (-3.5)) < 1e-6 && fabs(p3.y - 4.25) < 1e-6,
               "standardWindowButtonGroupOffset preserves negative and fractional coordinates");

        [w1 setStandardWindowButtonGroupOffset: NSZeroPoint];
        NSPoint p4 = [w1 standardWindowButtonGroupOffset];
        expect(p4.x == 0.0 && p4.y == 0.0, "standardWindowButtonGroupOffset resets to NSZeroPoint");

        [w1 setValue: [NSValue valueWithPoint: NSMakePoint(7.0, -2.0)]
              forKey: @"standardWindowButtonGroupOffset"];
        NSPoint pk = [[w1 valueForKey: @"standardWindowButtonGroupOffset"] pointValue];
        NSPoint pd = [w1 standardWindowButtonGroupOffset];
        expect(fabs(pk.x - 7.0) < 1e-6 && fabs(pk.y - (-2.0)) < 1e-6
               && fabs(pd.x - 7.0) < 1e-6 && fabs(pd.y - (-2.0)) < 1e-6,
               "standardWindowButtonGroupOffset KVC round-trip");
    }

    [pool drain];
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
