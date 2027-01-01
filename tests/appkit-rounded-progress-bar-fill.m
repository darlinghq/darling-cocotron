// Copyright (C) 2026 Lubos Dolezel
//
// The filled part of a determinate NSProgressIndicator bar is as wide as on macOS 10.14: nothing for tiny
// fractions, the whole bar at the maximum and no thin sliver. Expected values: the number of blue columns in
// renders at 1x on macOS 10.14.4 (black-box observation, see vd-upstream/mac-probes/aqua-leftovers-progress-3.m);
// test_quirk_progress_bar_fill pins the QUIRK-tagged behaviour of the same name in NSGraphicsStyle.
// Passes on macOS 10.14.4.
#import <AppKit/AppKit.h>
#include "appkit-rounded-look.h"
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL %s line %d: %s\n", __func__, __LINE__, #c); failures++; } } while (0)

@interface ActiveWindow : NSWindow
@end
@implementation ActiveWindow
- (BOOL) isKeyWindow { return YES; }
- (BOOL) isMainWindow { return YES; }
@end
@interface ActiveApp : NSApplication
@end
@implementation ActiveApp
- (BOOL) isActive { return YES; }
@end

static NSWindow *window;

static int blueColumns(int width, double min, double max, double value) {
    NSProgressIndicator *p = [[[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, width, 14)] autorelease];
    [p setIndeterminate: NO];
    [p setMinValue: min];
    [p setMaxValue: max];
    [p setDoubleValue: value];
    [[window contentView] addSubview: p];
    NSBitmapImageRep *rep = [p bitmapImageRepForCachingDisplayInRect: [p bounds]];
    [p cacheDisplayInRect: [p bounds] toBitmapImageRep: rep];
    [p removeFromSuperview];
    int blue = 0;
    NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
    if (pw <= 0 || ph <= 0)
        return 0;
    double sx = width > 0 ? (double) pw / (double) width : 1.0;
    double sy = (double) ph / 14.0;
    NSInteger y0 = (NSInteger) floor(6 * sy), y1 = (NSInteger) floor(7 * sy);
    if (y0 < 0) y0 = 0;
    if (y0 >= ph) y0 = ph - 1;
    if (y1 <= y0) y1 = y0 + 1;
    if (y1 > ph) y1 = ph;
    for (int x = 0; x < width; x++) {
        NSInteger x0 = (NSInteger) floor(x * sx), x1 = (NSInteger) floor((x + 1) * sx);
        if (x0 < 0) x0 = 0;
        if (x0 >= pw) x0 = pw - 1;
        if (x1 <= x0) x1 = x0 + 1;
        if (x1 > pw) x1 = pw;
        double r = 0, b = 0, a = 0;
        NSInteger n = 0;
        for (NSInteger py = y0; py < y1; py++) {
            for (NSInteger px = x0; px < x1; px++) {
                NSColor *c = [[rep colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                if (c == nil)
                    continue;
                r += [c redComponent];
                b += [c blueComponent];
                a += [c alphaComponent];
                n++;
            }
        }
        // The 8 pt capsule end has antialiased coverage ~0.89 at row 6 on column 1.
        if (n > 0 && (b / n) * 255 > 150 && (r / n) < 0.5 && (a / n) > 0.5)
            blue++;
    }
    return blue;
}

static int expected(int width, double fraction) {
    int cols = (int) floor(width * fraction + 1e-6) - 1;
    return cols < 0 ? 0 : (cols > width - 2 ? width - 2 : cols);
}

static void test_quirk_progress_bar_fill(void) {
    int widths[] = {20, 37, 60, 100, 200};
    for (int w = 0; w < 5; w++)
        for (int v = 0; v <= 100; v++) {
            int got = blueColumns(widths[w], 0, 100, v);
            if (got != expected(widths[w], v / 100.0))
                fprintf(stderr, "  width %d value %d: %d columns, expected %d\n", widths[w], v, got, expected(widths[w], v / 100.0));
            CHECK(got == expected(widths[w], v / 100.0));
        }
    // the maximum fills the whole bar, whatever the range, and values beyond it do too
    CHECK(blueColumns(60, 0, 1, 1) == 58 && blueColumns(60, 10, 20, 20) == 58 && blueColumns(60, 0, 100, 120) == 58);
    // a value of one percent in a 60 point wide view, and one point short of the maximum, draw no sliver
    CHECK(blueColumns(60, 0, 100, 1) == 0 && blueColumns(60, 0, 100, 3) == 0);
    CHECK(blueColumns(60, 0, 100, 0) == 0);
}

int main(void) {
    @autoreleasepool {
        [ActiveApp sharedApplication];
        window = [[ActiveWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100) styleMask: NSTitledWindowMask
                                                   backing: NSBackingStoreBuffered defer: NO];
        [window makeKeyAndOrderFront: nil];
        test_quirk_progress_bar_fill();
    }
    if (failures) { printf("FAIL (%d)\n", failures); return 1; }
    printf("PASS\n");
    return 0;
}
