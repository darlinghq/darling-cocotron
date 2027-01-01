// A toolbar item with nothing to show as a label (label and possible labels all empty or nil) has its view or
// image centred in an icon-and-label toolbar. It keeps the height of a labelled item, so a label set later
// fits. An empty label with a possible label, labelled items, separators and icon-only toolbars are unchanged.
//
// Build: clang -framework AppKit -fno-objc-arc appkit-toolbar-empty-label-height.m
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } else printf("PASS line %d: %s\n", __LINE__, #c); } while (0)

@interface NSToolbarItem (PrivateSizes)
- (NSSize) sizeForSizeMode: (NSToolbarSizeMode) sizeMode displayMode: (NSToolbarDisplayMode) displayMode;
- (void) drawInRect: (NSRect) bounds highlighted: (BOOL) highlighted;
@end

@interface Delegate : NSObject <NSToolbarDelegate> {
  @public
    NSMutableDictionary *items;
}
@end

@implementation Delegate
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return @[ @"labelled", @"empty", @"nil", @"possible", @"image", @"labelledImage", @"tall", @"stretchy", @"stretchyLabelled", NSToolbarSeparatorItemIdentifier ];
}
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarDefaultItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    if ([identifier isEqual: @"labelled"] || [identifier isEqual: @"labelledImage"] || [identifier isEqual: @"stretchyLabelled"])
        [item setLabel: @"Label"];
    else if ([identifier isEqual: @"nil"])
        [item setLabel: nil];
    else
        [item setLabel: @""];
    if ([identifier isEqual: @"possible"])
        [item setPossibleLabels: [NSSet setWithObject: @"Possible"]];
    if ([identifier isEqual: @"image"] || [identifier isEqual: @"labelledImage"]) {
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(32, 32)] autorelease];
        [image lockFocus];
        [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1] set];
        NSRectFill(NSMakeRect(0, 0, 32, 32));
        [image unlockFocus];
        [item setImage: image];
    } else {
        [item setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 60, [identifier isEqual: @"tall"] ? 50 : 22)] autorelease]];
    }
    if ([identifier hasPrefix: @"stretchy"]) {
        [[item view] setAutoresizingMask: NSViewHeightSizable];
        [item setMinSize: NSMakeSize(60, 22)];
        [item setMaxSize: NSMakeSize(60, 100)];
    }
    [items setObject: item forKey: identifier];
    return item;
}
@end

static CGFloat height(NSToolbarItem *item, NSToolbarDisplayMode mode) {
    return [item sizeForSizeMode: NSToolbarSizeModeRegular displayMode: mode].height;
}

// How far the item's view sits above the middle of the toolbar.
static CGFloat lift(NSToolbarItem *item) {
    NSView *view = [item view];
    NSView *bar = [[view superview] superview];
    NSRect viewRect = [view convertRect: [view bounds] toView: nil];
    NSRect barRect = [bar convertRect: [bar bounds] toView: nil];
    return NSMidY(viewRect) - NSMidY(barRect);
}

// Draws the item as its item view does, and measures the empty room below and above its red image.
static BOOL imageGaps(NSToolbarItem *item, NSToolbarDisplayMode mode, CGFloat *below, CGFloat *above) {
    NSInteger h = (NSInteger) height(item, mode);
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: 60
                                                                     pixelsHigh: h
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSCalibratedRGBColorSpace
                                                                    bytesPerRow: 0
                                                                   bitsPerPixel: 0] autorelease];
    [item setEnabled: YES];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [item drawInRect: NSMakeRect(0, 0, 60, h) highlighted: NO];
    [[NSGraphicsContext currentContext] flushGraphics];
    [NSGraphicsContext restoreGraphicsState];

    NSInteger top = -1, bottom = -1;
    for (NSInteger y = 0; y < h; y++) {
        NSColor *color = [rep colorAtX: 30 y: y];
        if ([color alphaComponent] > 0.5 && [color redComponent] > 0.5 && [color greenComponent] < 0.4) {
            if (top < 0)
                top = y;
            bottom = y;
        }
    }
    if (top < 0)
        return NO;
    *above = top;
    *below = h - 1 - bottom;
    return YES;
}

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];
}

static CGFloat itemHeight(NSToolbarItem *item) {
    return NSHeight([[[item view] superview] frame]);
}

static CGFloat barHeight(NSToolbarItem *item) {
    return NSHeight([[[[item view] superview] superview] frame]);
}

static BOOL inside(NSToolbarItem *item) {
    return NSContainsRect([[[item view] superview] bounds], [[item view] frame]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        Delegate *delegate = [[Delegate alloc] init];
        delegate->items = [[NSMutableDictionary alloc] init];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"empty-label"];
        [toolbar setDisplayMode: NSToolbarDisplayModeIconAndLabel];
        [toolbar setSizeMode: NSToolbarSizeModeRegular];
        [toolbar setDelegate: delegate];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 1100, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setToolbar: toolbar];
        [window orderFront: nil];
        [window display];
        spin();

        NSToolbarItem *labelled = delegate->items[@"labelled"];
        NSToolbarItem *empty = delegate->items[@"empty"];
        NSToolbarItem *none = delegate->items[@"nil"];
        NSToolbarItem *possible = delegate->items[@"possible"];
        NSToolbarItem *image = delegate->items[@"image"];
        NSToolbarItem *labelledImage = delegate->items[@"labelledImage"];
        NSToolbarItem *tall = delegate->items[@"tall"];
        NSToolbarItem *separator = [[toolbar items] lastObject];
        CHECK([[separator itemIdentifier] isEqual: NSToolbarSeparatorItemIdentifier]);

        CGFloat bare = height(labelled, NSToolbarDisplayModeIconOnly);
        CGFloat full = height(labelled, NSToolbarDisplayModeIconAndLabel);
        CHECK(full > bare);
        CHECK(height(empty, NSToolbarDisplayModeIconAndLabel) == full);
        // a nil label has no line height, as before
        CHECK(height(none, NSToolbarDisplayModeIconAndLabel) == bare);
        // an item without a view has the standard icon height, not the 22 points of the views above
        CGFloat imageFull = height(labelledImage, NSToolbarDisplayModeIconAndLabel);
        CHECK(fabs(imageFull - (40 + (full - bare))) <= 0.5); // 40 points and the label
        CHECK(height(image, NSToolbarDisplayModeIconAndLabel) == imageFull);
        CHECK(height(possible, NSToolbarDisplayModeIconAndLabel) == full);
        CHECK(height(separator, NSToolbarDisplayModeIconAndLabel) == imageFull);
        CHECK(height(empty, NSToolbarDisplayModeLabelOnly) == height(labelled, NSToolbarDisplayModeLabelOnly));
        CHECK(itemHeight(empty) == itemHeight(labelled));
        CGFloat bar = barHeight(labelled);

        CGFloat raised = lift(labelled);
        CHECK(raised > 5);
        CHECK(fabs(lift(possible) - raised) <= 1);
        CHECK(fabs(lift(empty)) <= 1);
        CHECK(fabs(lift(none)) <= 1);
        CHECK(fabs(lift(tall)) <= 1);
        CHECK(inside(tall));
        // a height-sizable view is as high as with a label, only centred
        NSToolbarItem *stretchy = delegate->items[@"stretchy"];
        CHECK(NSHeight([[stretchy view] frame]) == NSHeight([[delegate->items[@"stretchyLabelled"] view] frame]));
        CHECK(fabs(lift(stretchy)) <= 1);

        CGFloat below = 0, above = 0;
        CHECK(imageGaps(image, NSToolbarDisplayModeIconAndLabel, &below, &above) && fabs(below - above) <= 1);
        // the labelled image stays on top of its label
        CHECK(imageGaps(labelledImage, NSToolbarDisplayModeIconAndLabel, &below, &above) && fabs(below - (full - bare)) <= 1);

        // a label set later moves the view up, and removing it centres the view again
        [empty setLabel: @"Later"];
        spin();
        CHECK(fabs(lift(empty) - raised) <= 1);
        CHECK(barHeight(empty) == bar);
        [empty setLabel: @""];
        spin();
        CHECK(fabs(lift(empty)) <= 1);
        [empty setLabel: nil];
        spin();
        CHECK(fabs(lift(empty)) <= 1);
        [empty setLabel: @""];
        [empty setPossibleLabels: [NSSet setWithObject: @"Possible"]];
        spin();
        CHECK(fabs(lift(empty) - raised) <= 1);
        [empty setPossibleLabels: [NSSet set]];
        spin();
        CHECK(fabs(lift(empty)) <= 1);
        [image setLabel: @"Later"];
        CHECK(imageGaps(image, NSToolbarDisplayModeIconAndLabel, &below, &above) && fabs(below - (full - bare)) <= 1);
        [image setLabel: @""];

        [toolbar setDisplayMode: NSToolbarDisplayModeIconOnly];
        spin();
        CHECK(height(empty, NSToolbarDisplayModeIconOnly) == bare);
        CHECK(fabs(lift(empty)) <= 1);
        CHECK(fabs(lift(labelled)) <= 1);
        CHECK(fabs(lift(possible)) <= 1);
        // icon-only mode draws the image at the bottom of the item, as before
        CHECK(imageGaps(image, NSToolbarDisplayModeIconOnly, &below, &above) && below <= 1);
        [window close];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
