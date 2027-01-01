/*
 * Copyright (C) 2026 Cristian Magherusan-Stanciu
 *
 * -[NSToolbarItem setMenuIndicatorShown:forSegment:] is private: an application's own toolbar item class was reported
 * missing it. The test checks our choice that it sets the public menu indicator of the item's segmented control (the
 * view, or the control of a factory group) and otherwise does nothing. macOS behaviour was not observed.
 *
 * Build: clang -framework AppKit appkit-toolbar-item-menu-indicator.m
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
// CFLAGS: -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface NSToolbarItem (MenuIndicatorUnderTest)
- (void) setMenuIndicatorShown: (BOOL) shown forSegment: (NSInteger) segment;
- (NSView *) _contentView;
@end

@interface MyItem : NSToolbarItem
@end
@implementation MyItem
@end

@interface MyGroup : NSToolbarItemGroup
@end
@implementation MyGroup
@end

static NSSegmentedControl *segments(void) {
    NSSegmentedControl *control = [[[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)] autorelease];
    [control setSegmentCount: 2];
    return control;
}

static BOOL shows(NSView *control, NSInteger segment) {
    return [(NSSegmentedControl *) control showsMenuIndicatorForSegment: segment];
}

static BOOL survives(NSToolbarItem *item, NSInteger segment) {
    @try {
        [item setMenuIndicatorShown: YES forSegment: segment];
    } @catch (NSException *exception) {
        return NO;
    }
    return YES;
}

static NSArray *subitems(NSUInteger count) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++)
        [items addObject: [[[NSToolbarItem alloc] initWithItemIdentifier: @"sub"] autorelease]];
    return items;
}

static void checkViewItem(NSToolbarItem *item, const char *kind) {
    NSSegmentedControl *control = segments();
    [item setView: control];
    printf("%s\n", kind);

    // Fails if the method is removed, does not reach the view, or passes another segment on.
    expect(survives(item, 1) && shows(control, 1) && !shows(control, 0), "shows the indicator of that segment only");
    // Fails if the flag is ignored and YES is always set.
    [item setMenuIndicatorShown: NO forSegment: 1];
    expect(!shows(control, 1), "hides it again");
    // Fail if the lower or the upper bound check is removed.
    expect(survives(item, -1), "segment -1 does not raise");
    expect(survives(item, 2), "segment count does not raise");
    expect(!shows(control, 0) && !shows(control, 1), "out of range changes nothing");
}

int main(void) {
    @autoreleasepool {
        checkViewItem([[[MyItem alloc] initWithItemIdentifier: @"item"] autorelease], "item with a segmented view");
        checkViewItem([[[MyGroup alloc] initWithItemIdentifier: @"group"] autorelease], "group with a segmented view");

        NSToolbarItemGroup *group = [NSToolbarItemGroup groupWithItemIdentifier: @"factory"
                                                                         titles: @[ @"a", @"b" ]
                                                                  selectionMode: NSToolbarItemGroupSelectionModeMomentary
                                                                         labels: nil
                                                                         target: nil
                                                                         action: NULL];
        printf("factory group\n");
        // Fails if only -view is used, which is nil for a factory group.
        expect(survives(group, 0) && shows([group _contentView], 0), "shows the indicator on the group's control");
        expect(survives(group, -1) && survives(group, 2), "out of range does not raise");
        // Fails if the method keeps using a control from before the rebuild.
        [group setSubitems: subitems(3)];
        expect(survives(group, 2) && shows([group _contentView], 2), "set after a rebuild");

        // Fails if the method raises or asserts when there is no view.
        MyItem *bare = [[[MyItem alloc] initWithItemIdentifier: @"bare"] autorelease];
        expect(survives(bare, 0), "item without a view does nothing");

        // Fails if the view's class is not checked: a button has no -segmentCount.
        MyItem *other = [[[MyItem alloc] initWithItemIdentifier: @"other"] autorelease];
        [other setView: [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 40, 24)] autorelease]];
        expect(survives(other, 0), "item with another view does nothing");
    }
    return failures != 0;
}
