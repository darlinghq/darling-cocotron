/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// A momentary NSSegmentedControl shows no selected-segment highlight at rest, while a select-one control fills the
// selected segment. Evidence: black-box draw on macOS 26.1 (probe X5): select-one has a blue fill under the selected
// segment in all styles, momentary draws it like an unselected segment.
// Usage: appkit-segment-momentary-highlight, renders offscreen, one line per appearance, style and tracking mode.
// The background of segment 1, sampled away from its label, is compared between selectedSegment 1 and none.
// The textured styles draw no selection in momentary mode before the fix either: their rows pass before and after and
// are there for completeness, not as regression rows. Press rows (non-textured styles) drive -startTrackingAt:inView:
// with a synthetic point after one draw: the pressed segment 1 must differ from rest, segment 0 must not.
// Two more press rows: a pressed segment that was already selected programmatically, and a drag off the pressed segment.
// Prints PASS/FAIL; the exit code is 1 on any FAIL.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>
#include <stdlib.h>

enum { StyleSeparated = 8 }; // NSSegmentStyleSeparated, newer than the SDK header this tree has
enum { SegmentWidth = 90 };
enum { SameTolerance = 12, MinDifference = 24 }; // macOS 27 selected (50) vs unselected (20) ink diff is 30

@interface NSSegmentedCell (DarlingTracking)
- (NSInteger) _trackingSegment;
@end

static NSInteger lastTrackingSegment; // the cell's tracking segment at the last capture, for the failure output

// The pixel 8 points right of the left edge of the given segment, in the middle row; the label is centred and narrower.
// drag >= 0 then moves the pointer to the centre of that segment before the capture.
// press >= 0 starts tracking on that segment (momentary), after one draw so the cell knows its frame.
static void backgroundPixel(NSView *content, NSInteger styleValue, NSString *appearance, NSSegmentSwitchTracking mode,
                            NSInteger selected, NSInteger press, NSInteger drag, NSInteger sample, int out[4]) {
    NSRect frame = NSMakeRect(10, 10, 3 * SegmentWidth, 28);
    NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: frame];
    [control setSegmentCount: 3];
    for (int i = 0; i < 3; i++)
        [control setWidth: SegmentWidth forSegment: i];
    [control setLabel: @"One" forSegment: 0];
    [control setLabel: @"Two" forSegment: 1];
    [control setLabel: @"Three" forSegment: 2];
    [control setSegmentStyle: (NSSegmentStyle) styleValue];
    [[control cell] setTrackingMode: mode];
    [control setSelectedSegment: selected];
    [content addSubview: control];
    [control setAppearance: [NSAppearance appearanceNamed: appearance]];
    [control setFrame: frame];

    NSBitmapImageRep *rep = [control bitmapImageRepForCachingDisplayInRect: [control bounds]];
    [control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
    if (press >= 0) {
        NSPoint point = [control convertPoint: NSMakePoint(press * SegmentWidth + SegmentWidth / 2, 14) toView: nil];
        [[control cell] startTrackingAt: point inView: control];
        NSPoint last = point;
        if (drag >= 0) {
            last = [control convertPoint: NSMakePoint(drag * SegmentWidth + SegmentWidth / 2, 14) toView: nil];
            [[control cell] continueTracking: point at: last inView: control];
        }
        rep = [control bitmapImageRepForCachingDisplayInRect: [control bounds]];
        [control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
        lastTrackingSegment = [(NSSegmentedCell *) [control cell] _trackingSegment];
        [[control cell] stopTracking: last at: last inView: control mouseIsUp: NO];
    }
    double sx = (double) [rep pixelsWide] / NSWidth([control bounds]);
    double sy = (double) [rep pixelsHigh] / NSHeight([control bounds]);
    NSInteger x = (NSInteger) ((sample * SegmentWidth + 8) * sx), y = (NSInteger) (NSHeight([control bounds]) / 2 * sy);
    unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * [rep samplesPerPixel];

    for (int i = 0; i < 4; i++)
        out[i] = i < [rep samplesPerPixel] ? p[i] : 255;
    [control removeFromSuperview];
    [control release];
}

static int distance(const int a[4], const int b[4]) {
    return abs(a[0] - b[0]) + abs(a[1] - b[1]) + abs(a[2] - b[2]) + abs(a[3] - b[3]);
}

int main(int argc, char **argv) {
    int failures = 0, runs = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSInteger styles[] = {NSSegmentStyleAutomatic, NSSegmentStyleRounded, NSSegmentStyleRoundRect,
                              NSSegmentStyleTexturedRounded, NSSegmentStyleCapsule, NSSegmentStyleSmallSquare,
                              NSSegmentStyleTexturedSquare, StyleSeparated};
        const char *styleNames[] = {"Automatic", "Rounded", "RoundRect", "TexturedRounded", "Capsule",
                                    "SmallSquare", "TexturedSquare", "Separated"};
        NSString *appearances[] = {NSAppearanceNameAqua, NSAppearanceNameDarkAqua};
        NSSegmentSwitchTracking modes[] = {NSSegmentSwitchTrackingSelectOne, NSSegmentSwitchTrackingMomentary};
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 60)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *content = [window contentView];

        for (int a = 0; a < 2; a++)
            for (int s = 0; s < 8; s++)
                for (int m = 0; m < 2; m++) {
                    int with[4], without[4];
                    backgroundPixel(content, styles[s], appearances[a], modes[m], 1, -1, -1, 1, with);
                    backgroundPixel(content, styles[s], appearances[a], modes[m], -1, -1, -1, 1, without);
                    int d = distance(with, without);
                    BOOL momentary = modes[m] == NSSegmentSwitchTrackingMomentary;
                    BOOL ok = momentary ? d <= SameTolerance : d >= MinDifference;
                    printf("%s %s %-15s %-9s selected vs none distance %3d\n", ok ? "PASS" : "FAIL", a ? "dark " : "light",
                           styleNames[s], momentary ? "Momentary" : "SelectOne", d);
                    if (!ok)
                        failures++;
                    runs++;
                }
        for (int a = 0; a < 2; a++)
            for (int s = 0; s < 8; s++) {
                if (styles[s] == NSSegmentStyleTexturedRounded || styles[s] == NSSegmentStyleTexturedSquare)
                    continue;
                int rest1[4], rest0[4], pressed1[4], pressed0[4];
                NSSegmentSwitchTracking mom = NSSegmentSwitchTrackingMomentary;
                backgroundPixel(content, styles[s], appearances[a], mom, -1, -1, -1, 1, rest1);
                backgroundPixel(content, styles[s], appearances[a], mom, -1, -1, -1, 0, rest0);
                backgroundPixel(content, styles[s], appearances[a], mom, -1, 1, -1, 1, pressed1);
                backgroundPixel(content, styles[s], appearances[a], mom, -1, 1, -1, 0, pressed0);
                int d1 = distance(pressed1, rest1), d0 = distance(pressed0, rest0);
                BOOL ok = d1 >= MinDifference && d0 <= SameTolerance;
                printf("%s %s %-15s Pressed   segment 1 vs rest %3d, segment 0 vs rest %3d\n", ok ? "PASS" : "FAIL",
                       a ? "dark " : "light", styleNames[s], d1, d0);
                if (!ok)
                    failures++;
                runs++;

                // a programmatic selection must not make the press toggle the highlight off (it toggled isSelected)
                int selPressed1[4], dragged1[4], dragged2[4], rest2[4];
                backgroundPixel(content, styles[s], appearances[a], mom, 1, 1, -1, 1, selPressed1);
                backgroundPixel(content, styles[s], appearances[a], mom, -1, -1, -1, 2, rest2);
                backgroundPixel(content, styles[s], appearances[a], mom, -1, 1, 2, 1, dragged1);
                backgroundPixel(content, styles[s], appearances[a], mom, -1, 1, 2, 2, dragged2);
                NSInteger dragTracking = lastTrackingSegment;
                int ds = distance(selPressed1, rest1), dd1 = distance(dragged1, rest1), dd2 = distance(dragged2, rest2);
                ok = ds >= MinDifference;
                printf("%s %s %-15s PressSel  selected segment 1 pressed vs rest %3d\n", ok ? "PASS" : "FAIL",
                       a ? "dark " : "light", styleNames[s], ds);
                if (!ok)
                    failures++;
                runs++;
                // the pointer has left the pressed segment: neither segment 1 nor segment 2 is highlighted
                ok = dd1 <= SameTolerance && dd2 <= SameTolerance;
                printf("%s %s %-15s Dragged   segment 1 vs rest %3d, segment 2 vs rest %3d, tracking segment %ld\n", ok ? "PASS" : "FAIL",
                       a ? "dark " : "light", styleNames[s], dd1, dd2, (long) dragTracking);
                if (!ok)
                    failures++;
                runs++;
            }
    }
    printf("%d combinations, %d failed\n", runs, failures);
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
