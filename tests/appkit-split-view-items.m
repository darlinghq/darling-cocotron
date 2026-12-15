#import <AppKit/AppKit.h>
#include <stdlib.h>

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        exit(1);
    }
}

static NSViewController *controllerWithView(void)
{
    NSViewController *controller = [[[NSViewController alloc] initWithNibName:nil bundle:nil] autorelease];
    controller.view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
    return controller;
}

static BOOL childrenMatchItems(NSSplitViewController *split)
{
    NSMutableArray *expected = [NSMutableArray array];
    for (NSSplitViewItem *item in split.splitViewItems)
        [expected addObject:item.viewController];
    return [split.childViewControllers isEqual:expected];
}

int main(void)
{
    @autoreleasepool
    {
        NSViewController *sidebarController = controllerWithView();
        NSViewController *listController = controllerWithView();
        NSViewController *detailController = controllerWithView();

        NSSplitViewItem *sidebar = [NSSplitViewItem sidebarWithViewController:sidebarController];
        expect(sidebar.behavior == NSSplitViewItemBehaviorSidebar, @"sidebar behavior");
        expect(sidebar.canCollapse, @"sidebars collapse");
        expect(sidebar.holdingPriority == NSLayoutPriorityDefaultLow + 10, @"sidebar holding priority");
        NSSplitViewItem *list = [NSSplitViewItem contentListWithViewController:listController];
        expect(list.behavior == NSSplitViewItemBehaviorContentList, @"content list behavior");
        NSSplitViewItem *detail = [NSSplitViewItem splitViewItemWithViewController:detailController];
        expect(detail.behavior == NSSplitViewItemBehaviorDefault && !detail.canCollapse, @"default item");

        NSSplitViewController *split = [[NSSplitViewController alloc] initWithNibName:nil bundle:nil];
        [split addSplitViewItem:sidebar];
        [split addSplitViewItem:detail];
        [split insertSplitViewItem:list atIndex:1];
        expect([split.splitViewItems isEqual:(@[ sidebar, list, detail ])], @"items keep insertion order");
        expect(childrenMatchItems(split), @"items' controllers are the children");
        expect(listController.parentViewController == split, @"item controller parent");

        (void)split.view;
        NSSplitView *splitView = split.splitView;
        expect(splitView.superview == split.view, @"the split view is inside the controller's view");
        expect([splitView.subviews isEqual:(@[ sidebarController.view.superview, listController.view.superview, detailController.view.superview ])],
               @"loading the view adds the wrappers of the item views in order");

        [split removeSplitViewItem:list];
        expect([split.splitViewItems isEqual:(@[ sidebar, detail ])], @"removeSplitViewItem:");
        expect(childrenMatchItems(split) && listController.parentViewController == nil, @"removal detaches the child");
        expect(listController.view.superview != nil && listController.view.superview.superview == nil,
               @"removal takes the wrapper out of the split view, and the view stays in its wrapper");

        NSViewController *extra = controllerWithView();
        [split insertChildViewController:extra atIndex:1];
        NSSplitViewItem *extraItem = [split splitViewItemForViewController:extra];
        expect(extraItem != nil && [split.splitViewItems indexOfObject:extraItem] == 1, @"adding a child creates an item");
        expect([splitView.subviews isEqual:(@[ sidebarController.view.superview, extra.view.superview, detailController.view.superview ])],
               @"a child added after loading is inserted in place");

        [extra removeFromParentViewController];
        expect([split.splitViewItems isEqual:(@[ sidebar, detail ])], @"removing a child removes its item");

        split.splitViewItems = @[ detail ];
        expect(childrenMatchItems(split) && sidebarController.parentViewController == nil, @"setSplitViewItems: syncs children");
        expect([splitView.subviews isEqual:(@[ detailController.view.superview ])], @"setSplitViewItems: syncs subviews");

        BOOL raised = NO;
        @try
        {
            [split removeSplitViewItem:list];
        }
        @catch (NSException *e)
        {
            raised = [e.name isEqual:NSInvalidArgumentException];
        }
        expect(raised, @"removing a foreign item raises");

        [split release];
        NSLog(@"PASS: NSSplitViewItem behaviors and NSSplitViewController items");
    }
    return 0;
}
