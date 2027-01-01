// Copyright (C) 2026 Lubos Dolezel
//
// Checks NSSplitViewController / NSSplitViewItem.holdingPriority behavior observed on macOS 26.1 (Mac probe X41):
// 1. Item holdingPriority is forwarded to the managed NSSplitView in both setup orders (items added before or after loadView).
// 2. A higher-priority sidebar item keeps its initial width (260) on initial layout at 1400 and across resizes (1000, 1600),
//    while the lower-priority editor pane absorbs the change (including when the lower-priority pane starts with NSZeroRect).
// 3. Updating item.holdingPriority after setup is reflected immediately in -[NSSplitView holdingPriorityForSubviewAtIndex:]
//    and takes effect on subsequent resizes without clobbering preferred lengths while alone.
// 4. Calling -[NSSplitView setHoldingPriority:forSubviewAtIndex:] directly on a controller-managed split view raises
//    NSInternalInconsistencyException and leaves the item's priority unchanged.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(name, cond) do { if (cond) printf("PASS %s\n", name); else { printf("FAIL %s\n", name); ++failures; } fflush(stdout); } while (0)

@interface FixedInitialVC : NSViewController
{
	NSRect _initialFrame;
}
@property NSRect initialFrame;
@end
@implementation FixedInitialVC
@synthesize initialFrame = _initialFrame;
- (void)loadView {
    NSView *v = [[[NSView alloc] initWithFrame:self.initialFrame] autorelease];
    [self setView:v];
}
@end

static void runOrder(BOOL itemsBeforeLoad, NSRect pane1Frame, const char *label) {
    FixedInitialVC *vc0 = [[[FixedInitialVC alloc] init] autorelease];
    vc0.initialFrame = NSMakeRect(0, 0, 260, 600);
    FixedInitialVC *vc1 = [[[FixedInitialVC alloc] init] autorelease];
    vc1.initialFrame = pane1Frame;

    NSSplitViewItem *item0 = [NSSplitViewItem sidebarWithViewController:vc0];
    [item0 setMinimumThickness:242];
    [item0 setHoldingPriority:490];

    NSSplitViewItem *item1 = [NSSplitViewItem splitViewItemWithViewController:vc1];
    [item1 setMinimumThickness:300];
    [item1 setHoldingPriority:250];

    NSSplitViewController *svc = [[[NSSplitViewController alloc] init] autorelease];
    NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1400, 600)
                                                 styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskResizable)
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO] autorelease];
    [win setReleasedWhenClosed:NO];

    if (itemsBeforeLoad) {
        [svc addSplitViewItem:item0];
        [svc addSplitViewItem:item1];
        [win setContentView:[svc view]];
        [win setContentSize:NSMakeSize(1400, 600)];
        [win layoutIfNeeded];
    } else {
        [win setContentView:[svc view]];
        [win setContentSize:NSMakeSize(1400, 600)];
        [win layoutIfNeeded];
        [svc addSplitViewItem:item0];
        [win layoutIfNeeded];
        // Changing priority while item0 is the sole visible pane must not overwrite its 260 preferred width with 1400.
        [item0 setHoldingPriority:480];
        [item0 setHoldingPriority:490];
        [svc addSplitViewItem:item1];
        [win layoutIfNeeded];
    }

    NSSplitView *sv = [svc splitView];
    CGFloat div = [sv dividerThickness];
    char buf[192];

    snprintf(buf, sizeof(buf), "%s: splitView reflects item holding priorities (490/250)", label);
    CHECK(buf, fabs([sv holdingPriorityForSubviewAtIndex:0] - 490.0) < 0.5 &&
               fabs([sv holdingPriorityForSubviewAtIndex:1] - 250.0) < 0.5);

    CGFloat w0_1400 = NSWidth([[vc0 view] frame]);
    CGFloat w1_1400 = NSWidth([[vc1 view] frame]);
    snprintf(buf, sizeof(buf), "%s: initial 1400 keeps sidebar 260 (got %.1f / %.1f)", label, w0_1400, w1_1400);
    CHECK(buf, fabs(w0_1400 - 260.0) < 1.0 && fabs(w1_1400 - (1400.0 - 260.0 - div)) < 1.0);

    [win setContentSize:NSMakeSize(1000, 600)];
    [win layoutIfNeeded];
    CGFloat w0_1000 = NSWidth([[vc0 view] frame]);
    CGFloat w1_1000 = NSWidth([[vc1 view] frame]);
    snprintf(buf, sizeof(buf), "%s: shrink to 1000 keeps sidebar 260 (got %.1f / %.1f)", label, w0_1000, w1_1000);
    CHECK(buf, fabs(w0_1000 - 260.0) < 1.0 && fabs(w1_1000 - (1000.0 - 260.0 - div)) < 1.0);

    [win setContentSize:NSMakeSize(1600, 600)];
    [win layoutIfNeeded];
    CGFloat w0_1600 = NSWidth([[vc0 view] frame]);
    CGFloat w1_1600 = NSWidth([[vc1 view] frame]);
    snprintf(buf, sizeof(buf), "%s: grow to 1600 keeps sidebar 260 (got %.1f / %.1f)", label, w0_1600, w1_1600);
    CHECK(buf, fabs(w0_1600 - 260.0) < 1.0 && fabs(w1_1600 - (1600.0 - 260.0 - div)) < 1.0);

    // Swap holding priorities at runtime: item1 now holds its 1600-width while item0 absorbs the next resize.
    CGFloat w1_beforeSwap = w1_1600;
    [item0 setHoldingPriority:240];
    [item1 setHoldingPriority:490];
    snprintf(buf, sizeof(buf), "%s: runtime priority updates propagate to splitView (240/490)", label);
    CHECK(buf, fabs([sv holdingPriorityForSubviewAtIndex:0] - 240.0) < 0.5 &&
               fabs([sv holdingPriorityForSubviewAtIndex:1] - 490.0) < 0.5);

    [win setContentSize:NSMakeSize(1800, 600)];
    [win layoutIfNeeded];
    CGFloat w0_1800 = NSWidth([[vc0 view] frame]);
    CGFloat w1_1800 = NSWidth([[vc1 view] frame]);
    snprintf(buf, sizeof(buf), "%s: after swapping priorities, item1 holds %.1f and item0 grows to %.1f", label, w1_1800, w0_1800);
    CHECK(buf, fabs(w1_1800 - w1_beforeSwap) < 1.0 && fabs(w0_1800 - 460.0) < 1.0);

    BOOL raised = NO;
    @try {
        [sv setHoldingPriority:300 forSubviewAtIndex:0];
    } @catch (NSException *ex) {
        raised = [[ex name] isEqualToString:NSInternalInconsistencyException];
    }
    snprintf(buf, sizeof(buf), "%s: direct splitView setHoldingPriority raises NSInternalInconsistencyException", label);
    CHECK(buf, raised && fabs([item0 holdingPriority] - 240.0) < 0.5 &&
               fabs([sv holdingPriorityForSubviewAtIndex:0] - 240.0) < 0.5);

    [win close];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        runOrder(YES, NSMakeRect(0, 0, 300, 600), "OrderA");
        runOrder(NO, NSMakeRect(0, 0, 300, 600), "OrderB");
        runOrder(YES, NSZeroRect, "OrderA-zeroEditor");
    }
    printf(failures ? "FAILED\n" : "ALL-PASS\n");
    return failures ? 1 : 0;
}
