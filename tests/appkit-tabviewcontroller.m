// Copyright (C) 2026 Lubos Dolezel
//
// NSTabViewController: defaults, the tab view and the view that holds it, adding, inserting and removing tab items
// (each item's view controller is a child view controller), the selection, the title that follows the selected tab,
// and the delegate callbacks that a subclass overrides. The expected values were observed on macOS 26.7.3, except the
// error cases and the title when propagation is off, which were observed on macOS 26.1 (probes tabsvc-11, -12 and -14).
// Build: clang -fno-objc-arc -framework AppKit appkit-tabviewcontroller.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define RAISES(stmt, exceptionName) do { \
    BOOL raised_ = NO; \
    @try { stmt; } @catch (NSException *e_) { raised_ = [[e_ name] isEqual: exceptionName]; } \
    if (!raised_) { printf("FAIL line %d: %s does not raise %s\n", __LINE__, #stmt, #exceptionName); failures++; } \
} while (0)

static NSMutableArray *selected;

@interface Controller : NSTabViewController
@end
@implementation Controller
- (void) tabView: (NSTabView *) tabView didSelectTabViewItem: (NSTabViewItem *) item {
    // NSTabView calls this with nil for a deselection; whether macOS does is not probed
    if (item != nil)
        [selected addObject: [item label]];
    [super tabView: tabView didSelectTabViewItem: item];
}
@end

static NSViewController *makeController(NSString *title) {
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease]];
    [controller setTitle: title];
    return controller;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        selected = [NSMutableArray array];

        NSTabViewController *plain = [[NSTabViewController alloc] init];
        CHECK([plain tabStyle] == NSTabViewControllerTabStyleSegmentedControlOnTop);
        CHECK([plain transitionOptions] == NSViewControllerTransitionAllowUserInteraction);
        CHECK([plain canPropagateSelectedChildViewControllerTitle]);
        CHECK(![plain isViewLoaded]);
        CHECK([[plain tabViewItems] count] == 0 && [plain selectedTabViewItemIndex] == -1);
        NSTabView *own = [plain tabView];
        CHECK(own != nil && ![plain isViewLoaded]);
        CHECK([own tabViewType] == NSNoTabsNoBorder && [own delegate] == plain);
        [plain loadView];
        CHECK([plain view] != nil && [plain view] != own && [own isDescendantOf: [plain view]]);
        [plain release];

        // a tab view the program provides keeps its look; the controller becomes its delegate
        NSTabView *mine = [[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
        Controller *controller = [[Controller alloc] init];
        [controller setTabView: mine];
        CHECK([controller tabView] == mine && [mine delegate] == controller && ![controller isViewLoaded]);
        [controller loadView];
        CHECK([controller view] != mine && [mine isDescendantOf: [controller view]]);
        CHECK([mine tabViewType] == NSTopTabsBezelBorder);

        NSViewController *one = makeController(@"One"), *two = makeController(@"Two");
        NSTabViewItem *itemOne = [NSTabViewItem tabViewItemWithViewController: one];
        NSTabViewItem *itemTwo = [NSTabViewItem tabViewItemWithViewController: two];
        CHECK([[itemOne label] isEqualToString: @"One"]);

        [controller addTabViewItem: itemOne];
        CHECK([[controller tabViewItems] count] == 1 && [mine numberOfTabViewItems] == 1);
        CHECK([[controller childViewControllers] count] == 1 && [controller selectedTabViewItemIndex] == 0);
        CHECK([selected count] == 1 && [[selected lastObject] isEqualToString: @"One"]);
        CHECK([[controller title] isEqualToString: @"One"]);	// the title follows the selected tab

        [controller insertTabViewItem: itemTwo atIndex: 0];
        CHECK([[controller tabViewItems] objectAtIndex: 0] == itemTwo);
        CHECK([[controller childViewControllers] objectAtIndex: 0] == two);
        CHECK([controller selectedTabViewItemIndex] == 1);	// the selection stays on the item it was on
        CHECK([controller tabViewItemForViewController: one] == itemOne);
        CHECK([controller tabViewItemForViewController: makeController(@"Other")] == nil);

        [controller setSelectedTabViewItemIndex: 0];
        CHECK([mine selectedTabViewItem] == itemTwo && [[controller title] isEqualToString: @"Two"]);
        // macOS 26.1: an index outside -1...count-1 raises and changes nothing; -1 deselects
        RAISES([controller setSelectedTabViewItemIndex: 9], NSInternalInconsistencyException);
        RAISES([controller setSelectedTabViewItemIndex: 2], NSInternalInconsistencyException);
        RAISES([controller setSelectedTabViewItemIndex: -2], NSInternalInconsistencyException);
        CHECK([controller selectedTabViewItemIndex] == 0 && [[controller title] isEqualToString: @"Two"]);
        // With the view loaded, macOS 26.1 did not give index -1 and a nil title after -1 (t1-out.txt:2-3); the
        // actual values are printed until a native run shows them. The unloaded case is the probed one (below).
        [controller setSelectedTabViewItemIndex: -1];
        printf("NOTE line %d: after -1 with the view loaded: index %ld, tab view selection %s, title %s\n", __LINE__,
               (long) [controller selectedTabViewItemIndex], [[[mine selectedTabViewItem] label] UTF8String] ?: "nil",
               [[controller title] UTF8String] ?: "nil");
        [controller setSelectedTabViewItemIndex: 0];

        // macOS 26.1: nil, an index outside 0...count and an item without a view controller raise; the same item
        // twice, or a second item for a view controller that has one, is ignored
        RAISES([controller addTabViewItem: nil], NSInternalInconsistencyException);
        RAISES([controller insertTabViewItem: nil atIndex: 0], NSInternalInconsistencyException);
        RAISES([controller insertTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeController(@"N")] atIndex: -1],
               NSInternalInconsistencyException);
        RAISES([controller insertTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeController(@"N")] atIndex: 3],
               NSInternalInconsistencyException);
        RAISES([controller addTabViewItem: [[[NSTabViewItem alloc] initWithIdentifier: @"plain"] autorelease]],
               NSInternalInconsistencyException);
        [controller addTabViewItem: itemTwo];
        [controller addTabViewItem: [NSTabViewItem tabViewItemWithViewController: two]];
        CHECK([[controller tabViewItems] count] == 2 && [[controller childViewControllers] count] == 2);
        CHECK([controller tabViewItemForViewController: two] == itemTwo);

        // macOS 26.1: removing nil, or an item whose view controller is not a child of this controller, raises
        NSTabViewItem *stranger = [NSTabViewItem tabViewItemWithViewController: makeController(@"S")];
        RAISES([controller removeTabViewItem: nil], NSInternalInconsistencyException);
        RAISES([controller removeTabViewItem: stranger], NSInternalInconsistencyException);
        CHECK([[controller tabViewItems] count] == 2);

        [controller removeTabViewItem: itemTwo];
        CHECK([[controller tabViewItems] count] == 1 && [[controller childViewControllers] count] == 1);
        CHECK([mine numberOfTabViewItems] == 1 && [two parentViewController] == nil);

        [controller setTabViewItems: [NSArray arrayWithObjects: itemTwo, itemOne, nil]];
        CHECK([[controller tabViewItems] count] == 2 && [[controller tabViewItems] objectAtIndex: 0] == itemTwo);
        CHECK([[controller childViewControllers] objectAtIndex: 1] == one);

        // macOS 26.1: with propagation off the title is the controller's own, or nil; on again, the selected child's
        [controller setSelectedTabViewItemIndex: 0];
        CHECK([[controller title] isEqualToString: @"Two"]);
        [controller setCanPropagateSelectedChildViewControllerTitle: NO];
        CHECK(![controller canPropagateSelectedChildViewControllerTitle] && [controller title] == nil);
        [controller setSelectedTabViewItemIndex: 1];
        CHECK([controller title] == nil);
        [controller setCanPropagateSelectedChildViewControllerTitle: YES];
        CHECK([[controller title] isEqualToString: @"One"]);
        [controller setTitle: @"Own"];
        [controller setSelectedTabViewItemIndex: 0];
        CHECK([[controller title] isEqualToString: @"Own"]);	// a title that was set stays
        [controller setCanPropagateSelectedChildViewControllerTitle: NO];
        CHECK([[controller title] isEqualToString: @"Own"]);
        [controller setTabStyle: NSTabViewControllerTabStyleToolbar];
        CHECK([controller tabStyle] == NSTabViewControllerTabStyleToolbar);
        [controller setTransitionOptions: NSViewControllerTransitionCrossfade];
        CHECK([controller transitionOptions] == NSViewControllerTransitionCrossfade);
        // macOS 26.1, probe tabsvc-11 (view not loaded): -1 deselects and the title goes with it
        NSTabViewController *unloaded = [[Controller alloc] init];
        [unloaded addTabViewItem: [NSTabViewItem tabViewItemWithViewController: makeController(@"U")]];
        CHECK([[unloaded title] isEqualToString: @"U"]);
        [unloaded setSelectedTabViewItemIndex: -1];
        CHECK([unloaded selectedTabViewItemIndex] == -1 && [unloaded title] == nil);
        [unloaded release];

        [controller release];
        [mine release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
