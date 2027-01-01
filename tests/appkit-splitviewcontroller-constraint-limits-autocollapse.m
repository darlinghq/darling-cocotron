/*
 Copyright (C) 2026 Darling Contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// Regression test for NSSplitViewController constraint-based thickness limits (at priority 490 so
// floating windows do not resize) and automatic collapsing/restoring of collapsible items when
// available space is narrower than the combined minimum thickness of visible panes.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

@interface NSSplitViewController (HidesLastDivider)
- (void) setHidesLastDivider: (BOOL) hides;
@end

static int failures;

#define CHECK(cond, ...) do { \
    if (cond) { printf("PASS: "); } else { printf("FAIL: "); failures++; } \
    printf(__VA_ARGS__); printf("\n"); \
} while (0)

static NSViewController *vcWithMinSize(CGFloat minW, CGFloat minH, CGFloat initW, CGFloat initH) {
    NSViewController *vc = [[[NSViewController alloc] initWithNibName: nil bundle: nil] autorelease];
    NSView *v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, initW, initH)] autorelease];
    if (minW > 0 || minH > 0) {
        [v setTranslatesAutoresizingMaskIntoConstraints: NO];
        if (minW > 0)
            [[v widthAnchor] constraintGreaterThanOrEqualToConstant: minW].active = YES;
        if (minH > 0)
            [[v heightAnchor] constraintGreaterThanOrEqualToConstant: minH].active = YES;
    }
    [vc setView: v];
    return vc;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Constraint-based minimumThickness & maximumThickness in a normal (floating) NSWindow:
        //    - Sidebar starts at initW=50 (< min=140) -> clamped up to >= 140 (fails before fix).
        //    - Dynamic max=160 clamps a wider sidebar down to <= 160 (fails before fix).
        //    - Window itself is NOT force-resized by item limits (priority 490 < WindowSizeStayPut 500).
        NSSplitViewController *svc = [[[NSSplitViewController alloc] init] autorelease];
        NSViewController *sideVC = vcWithMinSize(0, 0, 50, 400);
        NSViewController *mainVC = vcWithMinSize(0, 0, 500, 400);
        NSSplitViewItem *side = [NSSplitViewItem sidebarWithViewController: sideVC];
        [side setMinimumThickness: 140];
        [side setMaximumThickness: 220];
        [side setCanCollapse: NO];
        NSSplitViewItem *mainItem = [NSSplitViewItem splitViewItemWithViewController: mainVC];
        [svc addSplitViewItem: side];
        [svc addSplitViewItem: mainItem];

        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 400)
                                                  styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentViewController: svc];
        [w setContentSize: NSMakeSize(500, 400)];
        [w layoutIfNeeded];
        CGFloat sideW = NSWidth([[[side viewController] view] frame]);
        CGFloat winW = [w contentRectForFrameRect: [w frame]].size.width;
        CHECK(sideW >= 139.5 && sideW <= 220.5 && fabs(winW - 500) < 1.0,
              "floating window: min=140 lifts 50px sidebar without resizing window (side=%g win=%g)",
              sideW, winW);

        // Smaller floating window than inspector default (270) + contentList (200): must NOT grow window;
        // collapsible inspector auto-collapses instead.
        NSSplitViewController *fsvc = [[[NSSplitViewController alloc] init] autorelease];
        NSSplitViewItem *fList = [NSSplitViewItem contentListWithViewController: vcWithMinSize(0, 0, 200, 300)];
        NSSplitViewItem *fInsp = [NSSplitViewItem inspectorWithViewController: vcWithMinSize(0, 0, 270, 300)];
        [fsvc addSplitViewItem: fList];
        [fsvc addSplitViewItem: fInsp];
        NSWindow *fw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
        [fw setReleasedWhenClosed: NO];
        [fw setContentViewController: fsvc];
        [fw setContentSize: NSMakeSize(360, 300)];
        [fw layoutIfNeeded];
        CGFloat fwW = [fw contentRectForFrameRect: [fw frame]].size.width;
        CHECK(fabs(fwW - 360) < 1.0 && [fInsp isCollapsed] && ![fList isCollapsed],
              "floating window 360px: keeps 360px and auto-collapses inspector (win=%g inspCol=%d)",
              fwW, [fInsp isCollapsed]);
        [fw close];
        [fw release];

        // Dynamic maximumThickness clamps sidebar.
        [side setMinimumThickness: 100];
        [side setMaximumThickness: 120];
        [w layoutIfNeeded];
        sideW = NSWidth([[[side viewController] view] frame]);
        CHECK(sideW <= 120.5 && sideW >= 99.5,
              "dynamic maximumThickness=120 clamps sidebar (got %g)", sideW);

        // 2. Nested Mail-like 3-pane layout (direct 1276 -> 636 AND 1276 -> 800 -> 636 -> 1276).
        //    Window uses fullscreen style mask here only because Mail's @1000 inner width anchors (769px)
        //    would otherwise grow a floating window; Sway-tiled windows keep 636px via hasCompositorBoundSize.
        NSSplitViewController *inner = [[[NSSplitViewController alloc] init] autorelease];
        NSViewController *listVC = vcWithMinSize(400, 0, 400, 630);
        NSViewController *viewVC = vcWithMinSize(360, 0, 400, 630);
        NSSplitViewItem *listItem = [NSSplitViewItem contentListWithViewController: listVC];
        NSSplitViewItem *viewItem = [NSSplitViewItem splitViewItemWithViewController: viewVC];
        [viewItem setCanCollapse: YES];
        [inner addSplitViewItem: listItem];
        [inner addSplitViewItem: viewItem];

        NSSplitViewController *outer = [[[NSSplitViewController alloc] init] autorelease];
        NSViewController *mbVC = vcWithMinSize(36, 0, 200, 630);
        NSSplitViewItem *mbItem = [NSSplitViewItem sidebarWithViewController: mbVC];
        NSSplitViewItem *innerItem = [NSSplitViewItem splitViewItemWithViewController: inner];
        [outer addSplitViewItem: mbItem];
        [outer addSplitViewItem: innerItem];

        NSWindow *mailW = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1276, 630)
                                                      styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable |
                                                                 NSWindowStyleMaskFullScreen
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        [mailW setReleasedWhenClosed: NO];
        [mailW setContentViewController: outer];
        // the window takes the size of the controller's view, which has none here
        [mailW setContentSize: NSMakeSize(1276, 630)];
        [mailW layoutIfNeeded];

        // Before the application sizes the window, the container may still have no size.
        CHECK(![mbItem isCollapsed] && ![listItem isCollapsed] && ![viewItem isCollapsed],
              "first layout: nothing collapsed (win=%g outer=%g inner=%g side=%g mb=%d list=%d view=%d)",
              [mailW contentRectForFrameRect: [mailW frame]].size.width, NSWidth([[outer splitView] frame]),
              NSWidth([[inner splitView] frame]), NSWidth([[mbVC view] frame]),
              [mbItem isCollapsed], [listItem isCollapsed], [viewItem isCollapsed]);

        [mailW setContentSize: NSMakeSize(1276, 630)];
        [mailW layoutIfNeeded];
        CHECK(![mbItem isCollapsed] && ![listItem isCollapsed] && ![viewItem isCollapsed],
              "1276px: all 3 panes visible (mb=%d list=%d view=%d)",
              [mbItem isCollapsed], [listItem isCollapsed], [viewItem isCollapsed]);

        // Direct 1276 -> 636 shrink (Sway 50/50 tile when Compose opens).
        [mailW setContentSize: NSMakeSize(636, 630)];
        [mailW layoutIfNeeded];
        CHECK(![mbItem isCollapsed] && ![listItem isCollapsed] && [viewItem isCollapsed],
              "direct 1276->636: viewing pane auto-collapses and sidebar stays visible (mb=%d list=%d view=%d)",
              [mbItem isCollapsed], [listItem isCollapsed], [viewItem isCollapsed]);
        CHECK(NSWidth([[mbVC view] frame]) >= 139.5,
              "direct 1276->636: sidebar >= 140px, never crushed to 36px (got %g)", NSWidth([[mbVC view] frame]));
        CHECK(NSWidth([[inner splitView] frame]) <= 636.5 - NSWidth([[mbVC view] frame]),
              "direct 1276->636: inner split does not overflow (inner=%g side=%g)",
              NSWidth([[inner splitView] frame]), NSWidth([[mbVC view] frame]));

        // Restore to 1276 -> then step 1276 -> 800 -> 636 -> 1276.
        [mailW setContentSize: NSMakeSize(1276, 630)];
        [mailW layoutIfNeeded];
        CHECK(![mbItem isCollapsed] && ![listItem isCollapsed] && ![viewItem isCollapsed],
              "restore 1276px: all 3 panes visible again");

        [mailW setContentSize: NSMakeSize(800, 630)];
        [mailW layoutIfNeeded];
        CHECK([mbItem isCollapsed] && ![listItem isCollapsed] && ![viewItem isCollapsed],
              "800px: sidebar auto-collapses while list+view stay visible (mb=%d list=%d view=%d)",
              [mbItem isCollapsed], [listItem isCollapsed], [viewItem isCollapsed]);

        [mailW setContentSize: NSMakeSize(636, 630)];
        [mailW layoutIfNeeded];
        CHECK(![mbItem isCollapsed] && ![listItem isCollapsed] && [viewItem isCollapsed],
              "800->636: viewing pane collapses and outer restores sidebar (mb=%d list=%d view=%d)",
              [mbItem isCollapsed], [listItem isCollapsed], [viewItem isCollapsed]);

        [mailW setContentSize: NSMakeSize(1276, 630)];
        [mailW layoutIfNeeded];
        CHECK(![mbItem isCollapsed] && ![listItem isCollapsed] && ![viewItem isCollapsed],
              "636->1276: all 3 panes restored");

        // 3. User-collapsed sidebar via toggleSidebar: must NOT auto-expand on widen.
        [outer toggleSidebar: nil];
        CHECK([mbItem isCollapsed], "toggleSidebar: collapses sidebar");
        [mailW setContentSize: NSMakeSize(800, 630)];
        [mailW layoutIfNeeded];
        [mailW setContentSize: NSMakeSize(1276, 630)];
        [mailW layoutIfNeeded];
        CHECK([mbItem isCollapsed], "user-collapsed sidebar stays collapsed after window widens");

        // 4. Horizontal split view (vertical = NO) + dynamic setCanCollapse: YES.
        NSSplitViewController *hsvc = [[[NSSplitViewController alloc] init] autorelease];
        [[hsvc splitView] setVertical: NO];
        NSSplitViewItem *topItem = [NSSplitViewItem splitViewItemWithViewController: vcWithMinSize(0, 0, 300, 150)];
        NSSplitViewItem *botItem = [NSSplitViewItem splitViewItemWithViewController: vcWithMinSize(0, 0, 300, 150)];
        [topItem setMinimumThickness: 120];
        [botItem setMinimumThickness: 120];
        [hsvc addSplitViewItem: topItem];
        [hsvc addSplitViewItem: botItem];
        NSWindow *hw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 180)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
        [hw setReleasedWhenClosed: NO];
        [hw setContentViewController: hsvc];
        [hw setContentSize: NSMakeSize(300, 180)];
        [hw layoutIfNeeded];
        CHECK(![topItem isCollapsed] && ![botItem isCollapsed],
              "horizontal: neither collapses while canCollapse=NO");
        [botItem setCanCollapse: YES];
        [hw layoutIfNeeded];
        CHECK(![topItem isCollapsed] && [botItem isCollapsed],
              "horizontal: enabling setCanCollapse:YES triggers auto-collapse when too short");
        [hw setContentSize: NSMakeSize(300, 300)];
        [hw layoutIfNeeded];
        CHECK(![topItem isCollapsed] && ![botItem isCollapsed],
              "horizontal: widening height restores auto-collapsed pane");

        // 5. Thin divider with hidesLastDivider == NO accounts for kept last divider cleanly.
        NSSplitViewController *tsvc = [[[NSSplitViewController alloc] init] autorelease];
        [[tsvc splitView] setDividerStyle: NSSplitViewDividerStyleThin];
        [tsvc setHidesLastDivider: NO];
        NSSplitViewItem *t0 = [NSSplitViewItem splitViewItemWithViewController: vcWithMinSize(0, 0, 150, 200)];
        NSSplitViewItem *t1 = [NSSplitViewItem splitViewItemWithViewController: vcWithMinSize(0, 0, 150, 200)];
        [t0 setMinimumThickness: 150];
        [t1 setMinimumThickness: 150];
        [t1 setCanCollapse: YES];
        [tsvc addSplitViewItem: t0];
        [tsvc addSplitViewItem: t1];
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentViewController: tsvc];
        [tw setContentSize: NSMakeSize(300, 200)]; // 150 + 1 + 150 = 301 > 300 -> t1 auto-collapses
        [tw layoutIfNeeded];
        CHECK(![t0 isCollapsed] && [t1 isCollapsed],
              "thin hidesLastDivider=NO at 300px (<301): trailing item auto-collapses");
        [tw setContentSize: NSMakeSize(302, 200)]; // >= 301 -> t1 restores
        [tw layoutIfNeeded];
        CHECK(![t0 isCollapsed] && ![t1 isCollapsed],
              "thin hidesLastDivider=NO at 302px (>=301): trailing item restores");
        [tw close];
        [tw release];

        [w close];
        [w release];
        [mailW close];
        [mailW release];
        [hw close];
        [hw release];
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
