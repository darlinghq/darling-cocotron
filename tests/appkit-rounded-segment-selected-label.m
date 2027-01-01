/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// Coverage that a plain NSSegmentedControl draws the labels of its segments: the selected segment's rectangle holds
// label ink beyond what the same control draws with empty labels. Related to darlinghq/darling#3452 and #3451 (Xcode
// shows the selected segment as a fill without a label), which this does NOT reproduce: it passes on Darling, so the
// cause there is not reached by a plain control.
// Usage: appkit-segment-selected-label [key], renders offscreen into a bitmap, one line per combination of
// appearance, style, tracking mode and control size. With "key" the window is made key first (the active look);
// without it the window is not key (the inactive look). Prints PASS/FAIL; the exit code is 1 on any FAIL.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

enum { StyleSeparated = 8 }; // NSSegmentStyleSeparated, newer than the SDK header this tree has
// Label ink must exceed the ink of the same control with empty labels (bezel edges alone give about 100) by this much;
// real labels measured 239-600 pixels. Both renders use the same fixed segment width (segment widths otherwise follow
// the labels); 3 x SegmentWidth fits the 280 point control frame.
enum { SegmentWidth = 90 };
// Ink is counted in bitmap pixels, so the threshold is for a backing scale of 2 and is divided by the square of 2 / scale:
// at scale 1 (X11, or Wayland without scaling) the same label adds 69 to 113 pixels, which the fixed 100 failed.
enum { MinLabelInkAtScale2 = 100 };

// Darling-private (NSSegmentedCell.m); not in the SDK headers.
@interface NSSegmentedCell (DarlingSegmentRect)
- (NSRect) rectForSegment: (NSInteger) segment inFrame: (NSRect) frame;
@end

// Pixels in the middle rows of rect (view coordinates) that differ from the pixel of the same row 5 points
// from the rect's left edge, i.e. from the fill, by more than 90 in the sum of the channels.
static int inkPixels(NSBitmapImageRep *rep, NSView *view, NSRect rect) {
    double sx = (double) [rep pixelsWide] / NSWidth([view bounds]);
    double sy = (double) [rep pixelsHigh] / NSHeight([view bounds]);
    NSInteger spp = [rep samplesPerPixel], bpr = [rep bytesPerRow];
    unsigned char *data = [rep bitmapData];
    NSInteger x0 = (NSInteger) ((NSMinX(rect) + 6) * sx), x1 = (NSInteger) ((NSMaxX(rect) - 6) * sx);
    NSInteger baseX = (NSInteger) ((NSMinX(rect) + 5) * sx);
    double top = [view isFlipped] ? NSMinY(rect) : NSHeight([view bounds]) - NSMaxY(rect);
    NSInteger y0 = (NSInteger) ((top + NSHeight(rect) * 0.25) * sy), y1 = (NSInteger) ((top + NSHeight(rect) * 0.75) * sy);
    int count = 0;

    for (NSInteger y = y0; y < y1; y++) {
        unsigned char *row = data + y * bpr;
        unsigned char *base = row + baseX * spp;
        for (NSInteger x = x0; x < x1; x++) {
            unsigned char *p = row + x * spp;
            int diff = abs(p[0] - base[0]) + abs(p[1] - base[1]) + abs(p[2] - base[2]) +
                       (spp >= 4 ? abs(p[3] - base[3]) : 0);
            if (diff > 90)
                count++;
        }
    }
    return count;
}

int main(int argc, char **argv) {
    BOOL key = argc > 1 && strcmp(argv[1], "key") == 0;
    // The unselected segments are only checked on Darling. On macOS they draw their labels too (Mojave in every style and
    // appearance, macOS 26.7.3 in dark appearance and the Separated style); only a windowless light-appearance draw on
    // 26.7.3 shows none there, because the label color does not resolve without a window, so this bitmap measure would
    // be unreliable there.
    BOOL darling = access("/Volumes/SystemRoot", F_OK) == 0;
    if (![NSSegmentedCell instancesRespondToSelector: @selector(rectForSegment:inFrame:)]) {
        // the selector is Darling-private: absent off Darling is a skip, absent on Darling is a failure
        printf(darling ? "FAIL: NSSegmentedCell has no -rectForSegment:inFrame:\n"
                       : "SKIP: needs Darling's -[NSSegmentedCell rectForSegment:inFrame:]\n");
        return darling ? 1 : 0;
    }
    int failures = 0, runs = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSInteger styles[] = {NSSegmentStyleAutomatic, NSSegmentStyleRounded, NSSegmentStyleTexturedRounded,
                              NSSegmentStyleTexturedSquare, NSSegmentStyleCapsule, NSSegmentStyleSmallSquare,
                              StyleSeparated};
        const char *styleNames[] = {"Automatic", "Rounded", "TexturedRounded", "TexturedSquare", "Capsule",
                                    "SmallSquare", "Separated"};
        NSString *appearances[] = {NSAppearanceNameAqua, NSAppearanceNameDarkAqua};
        NSControlSize sizes[] = {NSRegularControlSize, NSSmallControlSize};
        NSSegmentSwitchTracking modes[] = {NSSegmentSwitchTrackingSelectOne, NSSegmentSwitchTrackingMomentary};
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 60)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *content = [window contentView];
        if (key) {
            [window makeKeyAndOrderFront: nil];
            // the Wayland backend makes the window key when the compositor says so
            NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 3];
            while (![window isKeyWindow] && [until timeIntervalSinceNow] > 0) {
                NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                                    untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                       inMode: NSDefaultRunLoopMode
                                                      dequeue: YES];
                if (event)
                    [NSApp sendEvent: event];
            }
        }
        printf("window key %d\n", [window isKeyWindow]);

        for (int a = 0; a < 2; a++)
            for (int s = 0; s < 7; s++)
                for (int m = 0; m < 2; m++)
                    for (int z = 0; z < 2; z++) {
                        int ink[2][3]; // [0] with labels, [1] with empty labels (baseline)
                        double scale = 1; // pixels per point of the bitmaps
                        for (int labelled = 1; labelled >= 0; labelled--) {
                            NSSegmentedControl *control = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(10, 10, 280, 28)];
                            [control setSegmentCount: 3];
                            for (int i = 0; i < 3; i++)
                                [control setWidth: SegmentWidth forSegment: i];
                            [control setLabel: labelled ? @"One" : @"" forSegment: 0];
                            [control setLabel: labelled ? @"Two" : @"" forSegment: 1];
                            [control setLabel: labelled ? @"Three" : @"" forSegment: 2];
                            [[control cell] setControlSize: sizes[z]];
                            [control setSegmentStyle: (NSSegmentStyle) styles[s]];
                            [[control cell] setTrackingMode: modes[m]];
                            [control setSelectedSegment: 1];
                            [content addSubview: control];
                            [control setAppearance: [NSAppearance appearanceNamed: appearances[a]]];
                            [control setFrame: NSMakeRect(10, 10, 280, 28)];

                            NSBitmapImageRep *rep = [control bitmapImageRepForCachingDisplayInRect: [control bounds]];
                            [control cacheDisplayInRect: [control bounds] toBitmapImageRep: rep];
                            scale = (double) [rep pixelsWide] / NSWidth([control bounds]);
                            NSCell *cell = [control cell];
                            for (int i = 0; i < 3; i++)
                                ink[1 - labelled][i] = inkPixels(rep, control, [(NSSegmentedCell *) cell rectForSegment: i inFrame: [control bounds]]);
                            [control removeFromSuperview];
                            [control release];
                        }
                        int extra[3];
                        int minInk = (int) (MinLabelInkAtScale2 * (scale / 2) * (scale / 2));
                        for (int i = 0; i < 3; i++)
                            extra[i] = ink[0][i] - ink[1][i];

                        // the selected label must add ink over the empty-label baseline; the unselected ones too, on Darling (see above)
                        BOOL ok = extra[1] > minInk && (!darling || (extra[0] > minInk && extra[2] > minInk));
                        printf("%s %s %-15s %-9s %-7s extra ink selected %4d unselected %4d %4d\n", ok ? "PASS" : "FAIL",
                               a ? "dark " : "light", styleNames[s], m ? "Momentary" : "SelectOne",
                               z ? "small" : "regular", extra[1], extra[0], extra[2]);
                        if (!ok)
                            failures++;
                        runs++;
                    }
    }
    printf("%d combinations, %d failed\n", runs, failures);
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
