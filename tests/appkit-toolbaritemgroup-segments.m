/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A toolbar item group made by a factory is shown by the toolbar as a segmented control: a segment for each subitem
 * with its image, or its label when it has none; the selection mode says how the segments track the mouse (select one,
 * select any, momentary); a click on a segment sets selectedIndex and sends the group's own action to the group's own
 * target, with the group as sender; setSelectedIndex: selects the segment in a select-one group.
 *
 * The control is the toolbar's own and is not the group's -view. Black-box observation on macOS 26.1 (probe p39,
 * section C, a factory group): -view is nil and does not respond to image, tag or isEnabled; initial image nil, tag -1,
 * enabled YES; after setEnabled:NO, setTag:7 and setImage: the group has image not nil, tag -1 and enabled NO, and a
 * subitem is still enabled; -setSubitems: keeps the nil view and the enabled state; a copy has the same nil view, is
 * enabled again, has tag -1 and keeps an image. Not observed: what is drawn, the click path, validation.
 * The control is reached here through the item's enclosing view, the view the toolbar installs.
 *
 * Needs a display (X11 or Wayland). No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

@interface NSToolbarItem (EnclosingViewForTests)
- (NSView *) _enclosingView;
@end

@interface Receiver : NSObject {
@public
    int count;
    id lastSender;
}
- (void) groupAction: (id) sender;
@end

@implementation Receiver
- (void) groupAction: (id) sender {
    count++;
    lastSender = sender;
}
@end

static Receiver *receiver;

static NSImage *image(void) {
    return [[[NSImage alloc] initWithSize: NSMakeSize(8, 8)] autorelease];
}

static NSArray *images(NSUInteger count) {
    NSMutableArray *array = [NSMutableArray array];

    while (count--)
        [array addObject: image()];
    return array;
}

@interface GroupDelegate : NSObject <NSToolbarDelegate>
@end

@implementation GroupDelegate
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar {
    return [NSArray arrayWithObjects: @"one", @"any", @"momentary", @"labelled", @"titled", @"empty", @"plain", @"mine", nil];
}
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    return [self toolbarAllowedItemIdentifiers: toolbar];
}
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar
      itemForItemIdentifier: (NSString *) identifier
  willBeInsertedIntoToolbar: (BOOL) flag
{
    NSToolbarItemGroupSelectionMode mode = NSToolbarItemGroupSelectionModeSelectOne;
    NSArray *labels = nil;
    NSUInteger count = 3;

    if ([identifier isEqual: @"any"])
        mode = NSToolbarItemGroupSelectionModeSelectAny;
    else if ([identifier isEqual: @"momentary"])
        mode = NSToolbarItemGroupSelectionModeMomentary;
    else if ([identifier isEqual: @"labelled"]) {
        labels = [NSArray arrayWithObjects: @"One", @"Two", nil];
        count = 2;
    } else if ([identifier isEqual: @"titled"]) {
        return [NSToolbarItemGroup groupWithItemIdentifier: identifier
                                                    titles: [NSArray arrayWithObjects: @"First", @"Second", nil]
                                             selectionMode: NSToolbarItemGroupSelectionModeSelectOne
                                                    labels: [NSArray arrayWithObjects: @"LabelOne", nil]
                                                    target: receiver
                                                    action: @selector(groupAction:)];
    } else if ([identifier isEqual: @"empty"])
        count = 0;
    else if ([identifier isEqual: @"plain"]) {
        NSToolbarItemGroup *plain = [[[NSToolbarItemGroup alloc] initWithItemIdentifier: identifier] autorelease];
        NSToolbarItem *subitem = [[[NSToolbarItem alloc] initWithItemIdentifier: @"s"] autorelease];

        [subitem setImage: image()];
        [plain setSubitems: [NSArray arrayWithObject: subitem]];
        return plain;
    }
    return [NSToolbarItemGroup groupWithItemIdentifier: identifier
                                                images: images(count)
                                         selectionMode: mode
                                                labels: labels
                                                target: receiver
                                                action: @selector(groupAction:)];
}
@end

static NSToolbarItem *itemNamed(NSToolbar *toolbar, NSString *name) {
    for (NSToolbarItem *item in [toolbar items])
        if ([[item itemIdentifier] isEqual: name])
            return item;
    return nil;
}

// The control the toolbar shows for the item: the content of the view the toolbar installs for it.
static NSSegmentedControl *controlOf(NSToolbarItem *item) {
    NSView *content = [[[item _enclosingView] subviews] lastObject];

    return [content isKindOfClass: [NSSegmentedControl class]] ? (NSSegmentedControl *) content : nil;
}

static NSEvent *mouse(NSEventType type, NSPoint inWindow, NSWindow *window) {
    return [NSEvent mouseEventWithType: type
                              location: inWindow
                         modifierFlags: 0
                             timestamp: [[NSProcessInfo processInfo] systemUptime]
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1];
}

// Clicks the middle of segment `index` of the control with the events the window server would send.
static void clickSegment(NSSegmentedControl *control, NSInteger index) {
    NSRect bounds = [control bounds];
    CGFloat width = NSWidth(bounds) / [control segmentCount];
    NSPoint point = [control convertPoint: NSMakePoint(NSMinX(bounds) + width * (index + 0.5), NSMidY(bounds)) toView: nil];
    NSWindow *window = [control window];
    NSEvent *event;

    [NSApp postEvent: mouse(NSEventTypeLeftMouseUp, point, window) atStart: NO];
    [window sendEvent: mouse(NSEventTypeLeftMouseDown, point, window)];
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: nil inMode: NSDefaultRunLoopMode dequeue: YES]))
        [NSApp sendEvent: event];
}

static void settle(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        receiver = [[[Receiver alloc] init] autorelease];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 900, 200)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        GroupDelegate *delegate = [[GroupDelegate alloc] init];
        NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier: @"group-segments"];
        [toolbar setDelegate: delegate];
        [window setToolbar: toolbar];
        [window orderFrontRegardless];
        settle();

        // the toolbar shows a segment for each subitem
        NSToolbarItemGroup *group = (NSToolbarItemGroup *) itemNamed(toolbar, @"one");
        NSSegmentedControl *control = controlOf(group);
        expect([group isKindOfClass: [NSToolbarItemGroup class]], "the toolbar made a group");
        expect(control != nil && [control window] == window, "the toolbar shows a segmented control for the group");
        expect([control segmentCount] == 3, "one segment per subitem");
        expect([control imageForSegment: 0] != nil && [control imageForSegment: 2] != nil, "a segment shows its subitem's image");
        expect([control trackingMode] == NSSegmentSwitchTrackingSelectOne, "select-one mode tracks select-one");
        expect([control selectedSegment] == -1, "no segment is selected at first");
        NSRect enclosing = [[group _enclosingView] bounds];
        expect(NSWidth([control frame]) > 0 && NSHeight([control frame]) > 0 && NSContainsRect(enclosing, [control frame]),
               "the control has a size and sits inside the item's view");
        expect([group minSize].width == NSWidth([control frame]) && [group maxSize].width == NSWidth([control frame]),
               "the item is as wide as its control");

        // P39 C: the group's own view, image, tag and enabled state
        expect([group view] == nil, "the group's view is nil");
        expect([group image] == nil && [group tag] == -1 && [group isEnabled], "initial image nil, tag -1, enabled");
        NSImage *icon = image();
        [group setEnabled: NO];
        [group setTag: 7];
        [group setImage: icon];
        expect([group image] != nil && [group tag] == -1 && ![group isEnabled],
               "after setEnabled:NO, setTag:7 and setImage: the group has an image, tag -1 and is disabled");
        NSToolbarItem *subitem = [[group subitems] objectAtIndex: 0];
        expect([subitem isEnabled] && [control isEnabledForSegment: 0], "a subitem and its segment are still enabled");
        expect(![control isEnabled], "the group's control is dimmed with the group");
        [group setSubitems: [group subitems]];
        NSSegmentedControl *rebuilt = controlOf(group);
        expect([group view] == nil && rebuilt != nil && rebuilt != control, "setSubitems: keeps the nil view and makes a new control");
        expect([group image] != nil && [group tag] == -1 && ![group isEnabled] && ![rebuilt isEnabled],
               "setSubitems: keeps image, tag -1 and the disabled state, on the new control too");
        [group setEnabled: YES];
        expect([group isEnabled] && [rebuilt isEnabled], "setEnabled:YES enables the group and its control");
        control = rebuilt;

        // modes and the selected segment
        NSToolbarItemGroup *any = (NSToolbarItemGroup *) itemNamed(toolbar, @"any");
        NSToolbarItemGroup *momentary = (NSToolbarItemGroup *) itemNamed(toolbar, @"momentary");
        expect([controlOf(any) trackingMode] == NSSegmentSwitchTrackingSelectAny, "select-any mode tracks select-any");
        expect([controlOf(momentary) trackingMode] == NSSegmentSwitchTrackingMomentary, "momentary mode tracks momentary");
        [any setSelectionMode: NSToolbarItemGroupSelectionModeMomentary];
        expect([controlOf(any) trackingMode] == NSSegmentSwitchTrackingMomentary, "setSelectionMode: changes the tracking");
        [group setSelectedIndex: 1];
        expect([control selectedSegment] == 1, "setSelectedIndex: selects the segment");

        // labels, subitems without an image
        NSToolbarItemGroup *labelled = (NSToolbarItemGroup *) itemNamed(toolbar, @"labelled");
        NSToolbarItem *bare = [[[NSToolbarItem alloc] initWithItemIdentifier: @"a"] autorelease];
        [bare setLabel: @"Bare"];
        [labelled setSubitems: [NSArray arrayWithObjects: bare, [[labelled subitems] objectAtIndex: 1], nil]];
        expect([[controlOf(labelled) labelForSegment: 0] isEqualToString: @"Bare"], "a subitem without an image shows its label");
        expect([controlOf(labelled) imageForSegment: 1] != nil, "a subitem with an image shows it");

        // a group made with the titles: factory shows each subitem's title on its segment
        NSToolbarItemGroup *titled = (NSToolbarItemGroup *) itemNamed(toolbar, @"titled");
        NSSegmentedControl *titledControl = controlOf(titled);
        expect(titledControl != nil && [titledControl segmentCount] == 2, "a titles group shows one segment per title");
        expect([[titledControl labelForSegment: 0] isEqualToString: @"First"],
               "a titled subitem shows its title rather than its label");
        expect([[titledControl labelForSegment: 1] isEqualToString: @"Second"],
               "a titled subitem without a label shows its title");
        NSToolbarItem *imgAndTitle = [[[NSToolbarItem alloc] initWithItemIdentifier: @"it"] autorelease];
        [imgAndTitle setImage: image()];
        [imgAndTitle setTitle: @"IgnoredTitle"];
        NSToolbarItem *emptyTitle = [[[NSToolbarItem alloc] initWithItemIdentifier: @"et"] autorelease];
        [emptyTitle setTitle: @""];
        [emptyTitle setLabel: @"FallbackLabel"];
        [titled setSubitems: [NSArray arrayWithObjects: imgAndTitle, emptyTitle, nil]];
        titledControl = controlOf(titled);
        expect([titledControl imageForSegment: 0] != nil,
               "a subitem with both image and title shows its image");
        expect([[titledControl labelForSegment: 1] isEqualToString: @"FallbackLabel"],
               "a subitem with empty title falls back to its label");

        // a group without subitems, a plain group and an application's view
        NSToolbarItemGroup *empty = (NSToolbarItemGroup *) itemNamed(toolbar, @"empty");
        expect(controlOf(empty) == nil && [empty view] == nil, "a group without subitems shows no control");
        [labelled setSubitems: [NSArray array]];
        expect(controlOf(labelled) == nil && [[[labelled _enclosingView] subviews] count] == 0, "no subitems, no control");
        NSToolbarItemGroup *plain = (NSToolbarItemGroup *) itemNamed(toolbar, @"plain");
        expect(controlOf(plain) == nil && [plain view] == nil, "a group made with initWithItemIdentifier: shows no control");
        [plain setTag: 5];
        expect([plain tag] == 5, "a plain group keeps the tag set on it");
        NSToolbarItemGroup *mine = (NSToolbarItemGroup *) itemNamed(toolbar, @"mine");
        NSView *own = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
        [mine setView: own];
        [mine setSelectionMode: NSToolbarItemGroupSelectionModeSelectAny];
        [mine setSelectedIndex: 1];
        [mine setSubitems: [NSArray arrayWithObject: bare]];
        expect([mine view] == own && [[[mine _enclosingView] subviews] lastObject] == own,
               "a view the application set is kept and shown");
        [mine setView: nil];
        expect(controlOf(mine) != nil, "without the application's view the group shows its control again");

        // clicks through the window, on the toolbar's control
        settle();
        group = (NSToolbarItemGroup *) itemNamed(toolbar, @"one");
        control = controlOf(group);
        expect([control isEnabled] && [control window] == window, "the control is in the window");
        clickSegment(control, 2);
        expect([group selectedIndex] == 2, "a click on segment 2 sets selectedIndex 2");
        expect(receiver->count == 1 && receiver->lastSender == group, "the group's action went to its target once, from the group");
        expect([group target] == receiver && [group action] == @selector(groupAction:),
               "the group answers the target and action set on it");
        clickSegment(control, 0);
        expect([group selectedIndex] == 0 && receiver->count == 2, "a click on segment 0 sets selectedIndex 0 and sends again");

        // a copy has a control of its own, is enabled again and has tag -1 (P39 C)
        [group setEnabled: NO];
        [group setTag: 9];
        NSToolbarItemGroup *copy = [[group copy] autorelease];
        NSSegmentedControl *copied = controlOf(copy);
        expect([copy view] == nil && copied != nil && copied != control && [copied segmentCount] == 3,
               "a copy has the nil view and a control of its own");
        expect([copy isEnabled] && [copied isEnabled] && [copy tag] == -1 && [copy image] != nil,
               "the copy is enabled again, has tag -1 and keeps an image");
        expect(![group isEnabled] && ![control isEnabled], "the original stays disabled");
        expect([copied target] == copy && [copy target] == receiver && [copy action] == @selector(groupAction:),
               "the copy's control sends to the copy, whose target and action are the original's");

        [window close];
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
