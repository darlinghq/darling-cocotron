// Copyright (C) 2026 Lubos Dolezel
//
// The toolbar style of NSTabViewController: the window's toolbar has an item for each tab and follows the tabs.
// Expected values: black-box observation on macOS 26.7.3. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSViewController *makeChild(NSString *title) {
    NSViewController *vc = [[[NSViewController alloc] init] autorelease];
    [vc setTitle: title];
    [vc setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease]];
    return vc;
}

static NSTabViewItem *addTab(NSTabViewController *t, NSString *title, NSString *identifier) {
    NSTabViewItem *item = [NSTabViewItem tabViewItemWithViewController: makeChild(title)];
    if (identifier != nil)
        [item setIdentifier: identifier];
    [t addTabViewItem: item];
    return item;
}

static NSTabViewController *makeController(Class class) {
    NSTabViewController *t = [[class alloc] init];
    [t setTabStyle: NSTabViewControllerTabStyleToolbar];
    return t;
}

static NSWindow *makeWindow(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
            styleMask: NSTitledWindowMask | NSResizableWindowMask backing: NSBackingStoreBuffered defer: YES];
    [window setReleasedWhenClosed: NO];
    return window;
}

static NSString *identifiersOf(NSWindow *window) {
    return [[[[window toolbar] items] valueForKey: @"itemIdentifier"] componentsJoinedByString: @","];
}

static void click(NSWindow *window, NSUInteger index) {
    NSToolbarItem *item = [[[window toolbar] items] objectAtIndex: index];
    CHECK([item action] != NULL);
    [NSApp sendAction: [item action] to: [item target] from: item];
}

static void test_items(void) {
    NSTabViewController *t = makeController([NSTabViewController class]);
    NSTabViewItem *a = addTab(t, @"A", @"a");
    addTab(t, @"B", @"b");
    NSTabViewItem *unnamed = addTab(t, @"D", nil);
    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(16, 16)] autorelease];
    [a setImage: image];
    [a setToolTip: @"tip"];
    CHECK([a image] == image && [[a toolTip] isEqual: @"tip"]);

    NSWindow *window = makeWindow();
    CHECK([window toolbar] == nil);
    [window setContentViewController: t];
    NSToolbar *toolbar = [window toolbar];
    CHECK(toolbar != nil && [toolbar isVisible]);
    CHECK([toolbar displayMode] == NSToolbarDisplayModeIconAndLabel);
    CHECK(![toolbar allowsUserCustomization] && ![toolbar autosavesConfiguration]);
    CHECK([[toolbar items] count] == 3 && [[toolbar selectedItemIdentifier] isEqual: @"a"]);
    CHECK([identifiersOf(window) hasPrefix: @"a,b,"]);
    CHECK([[[[toolbar items] lastObject] itemIdentifier] isEqual: [unnamed identifier]]);
    NSToolbarItem *item = [[toolbar items] objectAtIndex: 0];
    CHECK([[item label] isEqual: @"A"] && [[item paletteLabel] isEqual: @"A"]);
    CHECK([[item toolTip] isEqual: @"tip"] && [item image] != nil);
    CHECK([[[toolbar items] objectAtIndex: 1] image] == nil);

    // The selection follows clicks and the controller; the toolbar's own selection does not select a tab.
    click(window, 1);
    CHECK([t selectedTabViewItemIndex] == 1 && [[toolbar selectedItemIdentifier] isEqual: @"b"]);
    [t setSelectedTabViewItemIndex: 0];
    CHECK([[toolbar selectedItemIdentifier] isEqual: @"a"]);
    [toolbar setSelectedItemIdentifier: @"b"];
    CHECK([t selectedTabViewItemIndex] == 0);
    [t setSelectedTabViewItemIndex: 1];
    [t setSelectedTabViewItemIndex: 0];
    CHECK([[toolbar selectedItemIdentifier] isEqual: @"a"]);

    // Changes of the tabs reach the same toolbar.
    [a setLabel: @"A2"];
    [a setImage: nil];
    [a setToolTip: @"new"];
    CHECK([[item label] isEqual: @"A2"] && [item image] == nil && [[item toolTip] isEqual: @"new"]);
    addTab(t, @"E", @"e");
    CHECK([[toolbar items] count] == 4 && [[[[toolbar items] lastObject] label] isEqual: @"E"]);
    [t removeTabViewItem: a];
    CHECK([identifiersOf(window) hasPrefix: @"b,"] && [[toolbar items] count] == 3);
    CHECK([[toolbar selectedItemIdentifier] isEqual: @"b"] && [window toolbar] == toolbar);
    [t insertTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeChild(@"first")] atIndex: 0];
    CHECK([[[[toolbar items] objectAtIndex: 0] label] isEqual: @"first"] && [[toolbar items] count] == 4);
    [window release];
    [t release];
}

static void test_window_changes(void) {
    NSTabViewController *t = makeController([NSTabViewController class]);
    addTab(t, @"A", @"a");
    NSWindow *window = makeWindow();
    NSToolbar *mine = [[[NSToolbar alloc] initWithIdentifier: @"mine"] autorelease];
    [window setToolbar: mine];
    [window setContentViewController: t];
    CHECK([window toolbar] != mine && [identifiersOf(window) isEqual: @"a"]);

    // Another style takes the toolbar away; the program's own does not come back.
    [t setTabStyle: NSTabViewControllerTabStyleUnspecified];
    CHECK([window toolbar] == nil);
    [t setTabStyle: NSTabViewControllerTabStyleToolbar];
    CHECK([identifiersOf(window) isEqual: @"a"]);
    [t setTabStyle: NSTabViewControllerTabStyleSegmentedControlOnTop];
    CHECK([window toolbar] == nil);
    [t setTabStyle: NSTabViewControllerTabStyleToolbar];

    // So does the view leaving the window.
    [window setContentViewController: makeChild(@"other")];
    CHECK([window toolbar] == nil);

    // A plain content view, then a subview in another window.
    [window setContentView: [t view]];
    CHECK([identifiersOf(window) isEqual: @"a"]);
    NSWindow *second = makeWindow();
    [[second contentView] addSubview: [t view]];
    CHECK([window toolbar] == nil && [identifiersOf(second) isEqual: @"a"]);

    // A toolbar the program took away does not come back with a new tab, and one it set stays.
    [second setToolbar: nil];
    addTab(t, @"B", @"b");
    CHECK([second toolbar] == nil);
    [second setToolbar: mine];
    [[t view] removeFromSuperview];
    CHECK([second toolbar] == mine);
    [window release];
    [second release];
    [t release];
}

static void test_no_tabs(void) {
    NSTabViewController *t = makeController([NSTabViewController class]);
    NSWindow *window = makeWindow();
    [window setContentViewController: t];
    CHECK([window toolbar] != nil && [[[window toolbar] items] count] == 0 && [[window toolbar] selectedItemIdentifier] == nil);
    addTab(t, @"A", @"x");
    CHECK([identifiersOf(window) isEqual: @"x"]);
    // Darling only: the toolbar grew from nothing to the height of its items.
    if ([[window toolbar] respondsToSelector: @selector(visibleHeight)])
        CHECK([[[window toolbar] valueForKey: @"visibleHeight"] doubleValue] >= 40);
    [window release];
    [t release];

    // Tabs with the same identifier share an item. Not checked: macOS 26.7.3 raises when such a tab is added while the
    // toolbar is there, and Darling shares the item then too.
    t = makeController([NSTabViewController class]);
    addTab(t, @"A", @"x");
    addTab(t, @"B", @"x");
    window = makeWindow();
    [window setContentViewController: t];
    CHECK([identifiersOf(window) isEqual: @"x"]);
    [window release];
    [t release];

    // Any other toolbar gets nothing from the controller.
    t = makeController([NSTabViewController class]);
    addTab(t, @"A", @"a");
    NSToolbar *other = [[[NSToolbar alloc] initWithIdentifier: @"other"] autorelease];
    CHECK([[t toolbarDefaultItemIdentifiers: other] count] == 0);
    CHECK([[t toolbarAllowedItemIdentifiers: other] count] == 0);
    CHECK([[t toolbarSelectableItemIdentifiers: other] count] == 0);
    CHECK([t toolbar: other itemForItemIdentifier: @"a" willBeInsertedIntoToolbar: YES] == nil);
    [t release];
}

// A subclass that centres the tabs and refuses one of them.
@interface CentredTabs : NSTabViewController
@end
@implementation CentredTabs
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar {
    NSMutableArray *identifiers = [NSMutableArray arrayWithObject: NSToolbarFlexibleSpaceItemIdentifier];
    [identifiers addObjectsFromArray: [super toolbarDefaultItemIdentifiers: toolbar]];
    [identifiers addObject: NSToolbarFlexibleSpaceItemIdentifier];
    return identifiers;
}
- (BOOL) tabView: (NSTabView *) tabView shouldSelectTabViewItem: (NSTabViewItem *) item {
    return ![[item identifier] isEqual: @"no"] && [super tabView: tabView shouldSelectTabViewItem: item];
}
@end

static void test_subclass(void) {
    NSTabViewController *t = makeController([CentredTabs class]);
    addTab(t, @"A", @"a");
    addTab(t, @"No", @"no");
    NSWindow *window = makeWindow();
    [window setContentViewController: t];
    NSString *space = NSToolbarFlexibleSpaceItemIdentifier;
    CHECK([identifiersOf(window) isEqual: ([NSString stringWithFormat: @"%@,a,no,%@", space, space])]);
    addTab(t, @"B", @"b");
    CHECK([identifiersOf(window) isEqual: ([NSString stringWithFormat: @"%@,a,no,b,%@", space, space])]);
    click(window, 2);
    CHECK([t selectedTabViewItemIndex] == 0 && [[[window toolbar] selectedItemIdentifier] isEqual: @"a"]);
    [window release];
    [t release];
}

// A subclass that changes the item it gets from super, and the tab on the way.
@interface RenamedTabs : NSTabViewController
@end
@implementation RenamedTabs
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    for (NSTabViewItem *tab in [self tabViewItems])
        [tab setToolTip: @"from the subclass"];
    NSToolbarItem *item = [super toolbar: toolbar itemForItemIdentifier: identifier willBeInsertedIntoToolbar: flag];
    [item setLabel: @"renamed"];
    return item;
}
@end

static void test_changed_items(void) {
    NSTabViewController *t = makeController([RenamedTabs class]);
    NSTabViewItem *a = addTab(t, @"A", @"a");
    addTab(t, @"B", @"b");
    NSWindow *window = makeWindow();
    [window setContentViewController: t];
    CHECK([[[[window toolbar] items] valueForKey: @"label"] isEqual: (@[@"renamed", @"renamed"])]);
    [t setSelectedTabViewItemIndex: 1];
    CHECK([[[[[window toolbar] items] objectAtIndex: 0] label] isEqual: @"renamed"]);
    // A tab that comes back.
    [[a retain] autorelease];
    [t removeTabViewItem: a];
    [t insertTabViewItem: a atIndex: 0];
    CHECK([identifiersOf(window) isEqual: @"a,b"]);
    CHECK([[[[window toolbar] items] valueForKey: @"label"] isEqual: (@[@"renamed", @"renamed"])]);
    click(window, 0);
    CHECK([t selectedTabViewItemIndex] == 0);
    // Darling only: the toolbar follows a changed identifier. On macOS 26.7.3 the item identifiers or the selected one
    // are not these.
    if ([[window toolbar] respondsToSelector: @selector(visibleHeight)]) {
        [a setIdentifier: @"a2"];
        CHECK([identifiersOf(window) isEqual: @"a2,b"] && [[[window toolbar] selectedItemIdentifier] isEqual: @"a2"]);
        [t setSelectedTabViewItemIndex: 1];
        click(window, 0);
        CHECK([t selectedTabViewItemIndex] == 0);
    }
    [window release];
    [t release];
}

// A tab view does not touch a delegate of another class, which can be gone by then, when it leaves its window.
@interface QuietDelegate : NSObject <NSTabViewDelegate>
@end
static int asked;
@implementation QuietDelegate
- (BOOL) respondsToSelector: (SEL) selector {
    asked++;
    return [super respondsToSelector: selector];
}
@end

static void test_other_delegate(void) {
    NSWindow *window = makeWindow();
    NSTabView *tabView = [[[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    QuietDelegate *delegate = [[QuietDelegate alloc] init];
    [tabView setDelegate: delegate];
    asked = 0;
    [[window contentView] addSubview: tabView];
    [tabView removeFromSuperview];
    CHECK(asked == 0);
    [tabView setDelegate: nil];
    [delegate release];
    [window release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_items();
        test_window_changes();
        test_no_tabs();
        test_subclass();
        test_changed_items();
        test_other_delegate();
    }
    if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
    printf("PASS\n");
    return 0;
}
