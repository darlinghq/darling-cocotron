// Private split view messages that an application sends. Also passes on macOS 26.
// Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL line %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface NSSplitViewController (Probed)
- (BOOL) hidesLastDivider;
- (void) setHidesLastDivider: (BOOL) flag;
- (BOOL) splitView: (NSSplitView *) splitView shouldHideDividerAtIndex: (int) index;
@end
@interface NSSplitViewItem (Probed)
- (BOOL) _hasBaseVibrancyEffect;
- (void) _setHasBaseVibrancyEffect: (BOOL) flag;
@end

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
}

static CGFloat leadingWidth(NSSplitViewController *controller) {
    NSView *view = [[[controller splitViewItems] firstObject] viewController].view;
    return NSWidth([view convertRect: [view bounds] toView: [controller splitView]]);
}

static CGFloat paneStart(NSSplitViewController *controller, NSUInteger i) {
    NSView *view = [[[controller splitViewItems] objectAtIndex: i] viewController].view;
    return NSMinX([view convertRect: [view bounds] toView: [controller splitView]]);
}

@interface WideDividers : NSSplitView
@end
@implementation WideDividers
- (CGFloat) dividerThickness { return 5; }
@end

@interface HidingDelegate : NSObject
@end
@implementation HidingDelegate
- (BOOL) splitView: (NSSplitView *) splitView shouldHideDividerAtIndex: (NSInteger) index { return YES; }
@end

@interface RecordingDividers : NSSplitView { @public int drawn, atEdge; NSRect edge; }
@end
@implementation RecordingDividers
- (void) drawDividerInRect: (NSRect) rect {
    drawn++;
    if (NSMinX(rect) <= 0) {
        atEdge++;
        edge = rect;
    }
}
@end

// A split view laid out by frame, with its first of three panes collapsed and a delegate that hides dividers.
static void testLeadingEdge(void) {
    RecordingDividers *splitView = [[[RecordingDividers alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
    HidingDelegate *delegate = [[HidingDelegate new] autorelease];
    [splitView setVertical: YES];
    [splitView setDividerStyle: NSSplitViewDividerStyleThin];
    [splitView setDelegate: (id) delegate];
    for (int i = 0; i < 3; i++)
        [splitView addSubview: [[[NSView alloc] initWithFrame: NSMakeRect(i * 200, 0, 199, 300)] autorelease]];
    [[[splitView subviews] objectAtIndex: 0] setHidden: YES];
    [splitView adjustSubviews];
    CGFloat start = NSMinX([[[splitView subviews] objectAtIndex: 1] frame]);
    printf("leading plain %g\n", start);
    CHECK(start == 0);

    // The hidden divider is drawn too, at the edge.
    splitView->drawn = splitView->atEdge = 0;
    [splitView cacheDisplayInRect: [splitView bounds]
                 toBitmapImageRep: [splitView bitmapImageRepForCachingDisplayInRect: [splitView bounds]]];
    printf("moved dividers drawn %d at edge %d\n", splitView->drawn, splitView->atEdge);
    printf("moved edge divider x %g width %g\n", NSMinX(splitView->edge), NSWidth(splitView->edge));
    CHECK(splitView->drawn == 2 && splitView->atEdge == 1);
    CHECK(NSMinX(splitView->edge) == 0 && NSWidth(splitView->edge) == 1);
    [splitView setDelegate: nil];
}

// A controller of collapsible panes with thin dividers, 600 wide, in a window.
static NSSplitViewController *makeController(int panes, NSSplitView *splitView, NSWindow **window) {
    NSSplitViewController *controller = [[NSSplitViewController new] autorelease];
    if (splitView != nil) {
        [splitView setVertical: YES];
        [controller setSplitView: splitView];
    }
    [[controller splitView] setDividerStyle: NSSplitViewDividerStyleThin];
    for (int i = 0; i < panes; i++) {
        NSViewController *child = [[NSViewController new] autorelease];
        [child setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease]];
        NSSplitViewItem *item = [NSSplitViewItem splitViewItemWithViewController: child];
        [item setCanCollapse: YES];
        [controller addSplitViewItem: item];
    }
    *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300) styleMask: NSWindowStyleMaskTitled
                                            backing: NSBackingStoreBuffered defer: NO];
    [*window setReleasedWhenClosed: NO];
    [[controller view] setFrame: NSMakeRect(0, 0, 600, 300)];
    [[*window contentView] addSubview: [controller view]];
    [*window makeKeyAndOrderFront: nil];
    [[*window contentView] layoutSubtreeIfNeeded];
    spin();
    return controller;
}

static void testHiddenDividers(void) {
    NSWindow *window;
    NSSplitViewController *controller = makeController(2, nil, &window);

    // A collapsed last pane stays collapsed, and the other keeps its width.
    [[[controller splitViewItems] lastObject] setCollapsed: YES];
    spin();
    [[controller splitView] setPosition: 600 ofDividerAtIndex: 0];
    CGFloat first = leadingWidth(controller);
    [[controller splitView] setPosition: 600 ofDividerAtIndex: 0];
    CGFloat second = leadingWidth(controller);
    printf("moved %g %g\n", first, second);
    CHECK(first == 600 && second == 600);
    // Brought back, it takes the position it is given.
    [[controller splitView] setPosition: 500 ofDividerAtIndex: 0];
    printf("moved back %g\n", leadingWidth(controller));
    CHECK(leadingWidth(controller) == 500);
    [window close];

    // The divider beside a collapsed first pane takes no room either.
    controller = makeController(3, nil, &window);
    [[[controller splitViewItems] firstObject] setCollapsed: YES];
    spin();
    printf("leading %g\n", paneStart(controller, 1));
    CHECK(paneStart(controller, 1) == 0);
    [window close];

    // A kept thin divider takes the thickness the split view reports.
    controller = makeController(2, [[[WideDividers alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease], &window);
    [controller setHidesLastDivider: NO];
    [[[controller splitViewItems] lastObject] setCollapsed: YES];
    spin();
    printf("kept %g\n", leadingWidth(controller));
    CHECK(leadingWidth(controller) == 595);
    [window close];
}

static void testSplit(void) {
    NSSplitViewController *controller = [[NSSplitViewController new] autorelease];
    [[controller splitView] setDividerStyle: NSSplitViewDividerStyleThin];
    for (int i = 0; i < 2; i++) {
        NSViewController *child = [[NSViewController new] autorelease];
        [child setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 300)] autorelease]];
        NSSplitViewItem *item = [NSSplitViewItem splitViewItemWithViewController: child];
        [item setCanCollapse: YES];
        CHECK(![item _hasBaseVibrancyEffect]);
        [item _setHasBaseVibrancyEffect: YES];
        CHECK([item _hasBaseVibrancyEffect] && [item canCollapse]);
        [controller addSplitViewItem: item];
    }
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
    [window setReleasedWhenClosed: NO];
    [[controller view] setFrame: NSMakeRect(0, 0, 600, 300)];
    [[window contentView] addSubview: [controller view]];
    [window makeKeyAndOrderFront: nil];
    [[window contentView] layoutSubtreeIfNeeded];
    spin();

    CHECK([controller hidesLastDivider]);
    CHECK([controller splitView: [controller splitView] shouldHideDividerAtIndex: 0]);
    [[[controller splitViewItems] lastObject] setCollapsed: YES];
    spin();
    CHECK(leadingWidth(controller) == 600);
    [controller setHidesLastDivider: NO];
    spin();
    CHECK(![controller hidesLastDivider]);
    CHECK(![controller splitView: [controller splitView] shouldHideDividerAtIndex: 0]);
    CHECK(leadingWidth(controller) == 599);
    [controller setHidesLastDivider: YES];
    spin();
    CHECK(leadingWidth(controller) == 600);

    // Only thin dividers are hidden.
    [[controller splitView] setDividerStyle: NSSplitViewDividerStyleThick];
    CHECK(![controller splitView: [controller splitView] shouldHideDividerAtIndex: 0]);
    [window close];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testSplit();
        testHiddenDividers();
        testLeadingEdge();
    }
    puts(failures ? "FAILED" : "PASS");
    return failures != 0;
}
