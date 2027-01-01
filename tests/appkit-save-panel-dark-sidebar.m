// Copyright (C) 2027 Lubos Dolezel
//
// The sidebar of the file panels follows the appearance: light greys under Aqua and dark ones under DarkAqua, with the
// selected row and the names readable on them. The panel is run modally and its sidebar is drawn into a bitmap.
// Needs a display. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static NSTableView *sidebarIn(NSView *view) {
    // the sidebar is the table that is not the file list (an outline view)
    if ([view isKindOfClass: [NSTableView class]] && ![view isKindOfClass: [NSOutlineView class]])
        return (NSTableView *) view;
    for (NSView *subview in [view subviews]) {
        NSTableView *found = sidebarIn(subview);
        if (found != nil)
            return found;
    }
    return nil;
}

static void check(BOOL ok, const char *appearance, const char *what, CGFloat value) {
    printf("%s %s: %s = %.0f\n", ok ? "PASS" : "FAIL", appearance, what, value * 255);
    failures += !ok;
}

static CGFloat level(NSBitmapImageRep *rep, NSInteger x, NSInteger y) {
    NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    return ([color redComponent] + [color greenComponent] + [color blueComponent]) / 3;
}

static void samplePanel(NSString *appearanceName, BOOL dark) {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    [panel setAppearance: [NSAppearance appearanceNamed: appearanceName]];
    [panel setDirectoryURL: [NSURL fileURLWithPath: @"/usr/share"]];
    const char *name = dark ? "DarkAqua" : "Aqua";
    __block BOOL sampled = NO;
    NSTimer *timer = [NSTimer timerWithTimeInterval: 1 repeats: NO block: ^(NSTimer *t) {
        NSTableView *sidebar = sidebarIn([panel contentView]);
        if (sidebar != nil && [sidebar numberOfRows] > 1) {
            [sidebar selectRowIndexes: [NSIndexSet indexSetWithIndex: 1] byExtendingSelection: NO];
            NSRect bounds = [sidebar visibleRect];
            NSBitmapImageRep *rep = [sidebar bitmapImageRepForCachingDisplayInRect: bounds];
            [sidebar cacheDisplayInRect: bounds toBitmapImageRep: rep];
            CGFloat scale = [rep pixelsWide] / NSWidth(bounds);
            // right of the names: the background of an unselected row, and the selection of the selected one
            NSRect first = [sidebar rectOfRow: 0], second = [sidebar rectOfRow: 1];
            NSInteger x = (NSWidth(bounds) - 3) * scale;
            CGFloat background = level(rep, x, (NSMidY(first) - NSMinY(bounds)) * scale);
            CGFloat selection = level(rep, x, (NSMidY(second) - NSMinY(bounds)) * scale);
            // the darkest and the lightest pixel of the first row tell the colour of its name
            CGFloat low = 1, high = 0;
            for (NSInteger py = (NSMinY(first) - NSMinY(bounds)) * scale; py < (NSMaxY(first) - NSMinY(bounds)) * scale; py++)
                for (NSInteger px = 28 * scale; px < x; px++) {
                    CGFloat v = level(rep, px, py);
                    low = MIN(low, v);
                    high = MAX(high, v);
                }
            if (dark) {
                check(background < 0.35, name, "background", background);
                check(selection > background + 0.04 && selection < 0.45, name, "selection", selection);
                check(high > background + 0.3, name, "lightest pixel of a name", high);
            } else {
                check(background > 0.88, name, "background", background);
                check(selection < background - 0.08 && selection > 0.7, name, "selection", selection);
                check(low < background - 0.5, name, "darkest pixel of a name", low);
            }
            sampled = YES;
        }
        [panel cancel: nil];
    }];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
    [panel runModal];
    check(sampled, name, "sidebar drawn", sampled);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        samplePanel(NSAppearanceNameAqua, NO);
        samplePanel(NSAppearanceNameDarkAqua, YES);
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
