// Copyright (C) 2026 Lubos Dolezel
//
// NSTabViewController: defaults, the tab view and the view that holds it, adding, inserting and removing tab items
// (each item's view controller is a child view controller), the selection, the title that follows the selected tab,
// and the delegate callbacks that a subclass overrides. The expected values were observed on macOS 26.7.3.
// Build: clang -fno-objc-arc -framework AppKit appkit-tabviewcontroller.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static NSMutableArray *selected;

@interface Controller : NSTabViewController
@end
@implementation Controller
- (void) tabView: (NSTabView *) tabView didSelectTabViewItem: (NSTabViewItem *) item {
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
        [controller setSelectedTabViewItemIndex: 9];	// out of range: nothing changes
        CHECK([controller selectedTabViewItemIndex] == 0);

        [controller removeTabViewItem: itemTwo];
        CHECK([[controller tabViewItems] count] == 1 && [[controller childViewControllers] count] == 1);
        CHECK([mine numberOfTabViewItems] == 1 && [two parentViewController] == nil);

        [controller setTabViewItems: [NSArray arrayWithObjects: itemTwo, itemOne, nil]];
        CHECK([[controller tabViewItems] count] == 2 && [[controller tabViewItems] objectAtIndex: 0] == itemTwo);
        CHECK([[controller childViewControllers] objectAtIndex: 1] == one);

        [controller setCanPropagateSelectedChildViewControllerTitle: NO];
        CHECK(![controller canPropagateSelectedChildViewControllerTitle]);
        [controller setTabStyle: NSTabViewControllerTabStyleToolbar];
        CHECK([controller tabStyle] == NSTabViewControllerTabStyleToolbar);
        [controller setTransitionOptions: NSViewControllerTransitionCrossfade];
        CHECK([controller transitionOptions] == NSViewControllerTransitionCrossfade);
        [controller release];
        [mine release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
