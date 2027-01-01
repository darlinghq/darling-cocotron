// Copyright (C) 2026 Lubos Dolezel
//
// A window takes the preferred content size of the view controller it shows, also inside a tab view, and follows the title
// of the controller it was made with.
// Expected values: black-box observation on macOS 26.7.3. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_SIZE(window, w, h) do { if (!becomes(window, NSMakeSize(w, h))) { \
    fprintf(stderr, "FAIL line %d: content is %s, not %s\n", __LINE__, \
            [NSStringFromSize([[window contentView] frame].size) UTF8String], #w " x " #h); failures++; } } while (0)

// The window gets the size at its next layout, not at once. Afterwards it has to stay.
static BOOL becomes(NSWindow *window, NSSize size) {
    for (int i = 0; i < 20 && !NSEqualSizes([[window contentView] frame].size, size); i++)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
    return NSEqualSizes([[window contentView] frame].size, size);
}

static NSViewController *makeController(NSString *title, CGFloat width, CGFloat height) {
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    [controller setTitle: title];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease]];
    [controller setPreferredContentSize: NSMakeSize(width, height)];
    return controller;
}

static NSWindow *makeWindow(void) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 300, 400, 300)
            styleMask: NSTitledWindowMask | NSResizableWindowMask backing: NSBackingStoreBuffered defer: YES];
    [window setReleasedWhenClosed: NO];
    return window;
}

static void done(NSWindow *window) {
    [window orderOut: nil];
    [window release];
}

static void test_plain(void) {
    NSViewController *controller = makeController(@"plain", 500, 400);
    NSWindow *window = makeWindow();
    [window setContentViewController: controller];
    [window orderFront: nil];
    CHECK_SIZE(window, 500, 400);
    CGFloat top = NSMaxY([window frame]);
    [controller setPreferredContentSize: NSMakeSize(250, 150)];
    CHECK_SIZE(window, 250, 150);
    CHECK(NSMaxY([window frame]) == top);
    // The program does not get another size while there is a preferred one.
    [window setContentSize: NSMakeSize(350, 300)];
    CHECK_SIZE(window, 250, 150);
    // Not a full size: the last one stays.
    [controller setPreferredContentSize: NSMakeSize(320, 0)];
    CHECK_SIZE(window, 250, 150);
    CHECK(NSEqualSizes([controller preferredContentSize], NSMakeSize(320, 0)));
    [controller setPreferredContentSize: NSZeroSize];
    CHECK_SIZE(window, 250, 150);
    CHECK([[window title] isEqual: @""]);
    // The program may have removed the constraints.
    [[controller view] removeConstraints: [[controller view] constraints]];
    [controller setPreferredContentSize: NSMakeSize(280, 180)];
    CHECK_SIZE(window, 280, 180);
    done(window);

    // Without a preferred size the program decides.
    controller = makeController(@"plain", 0, 0);
    window = makeWindow();
    [window setContentViewController: controller];
    [window orderFront: nil];
    CHECK_SIZE(window, 300, 200);
    [window setContentSize: NSMakeSize(350, 300)];
    CHECK_SIZE(window, 350, 300);
    done(window);
}

// Content that needs more room than the preferred size gets it, unless it asks for it weakly.
static void test_content_wins(NSLayoutPriority priority, CGFloat width) {
    NSViewController *controller = makeController(@"wide", 200, 100);
    NSView *view = [controller view], *inner = [[[NSView alloc] init] autorelease];
    [inner setTranslatesAutoresizingMaskIntoConstraints: NO];
    [view addSubview: inner];
    NSLayoutConstraint *wide = [[inner widthAnchor] constraintGreaterThanOrEqualToConstant: 400];
    [wide setPriority: priority];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects: wide,
            [[inner leadingAnchor] constraintEqualToAnchor: [view leadingAnchor]],
            [[inner trailingAnchor] constraintEqualToAnchor: [view trailingAnchor]],
            [[inner topAnchor] constraintEqualToAnchor: [view topAnchor]],
            [[inner bottomAnchor] constraintEqualToAnchor: [view bottomAnchor]], nil]];
    NSWindow *window = makeWindow();
    [window setContentViewController: controller];
    [window orderFront: nil];
    CHECK_SIZE(window, width, 100);
    done(window);
}

// The size belongs to the view the controller has now.
static void test_other_view(void) {
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    [controller setPreferredContentSize: NSMakeSize(450, 350)];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease]];
    NSView *old = [[[controller view] retain] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 310, 210)] autorelease]];
    CHECK([[old constraints] count] == 0);
    NSWindow *window = makeWindow();
    [window setContentViewController: controller];
    [window orderFront: nil];
    CHECK_SIZE(window, 450, 350);
    done(window);

    // A view that does not follow the size of its superview does not resize the window.
    controller = makeController(@"small", 0, 0);
    window = makeWindow();
    [[window contentView] addSubview: [controller view]];
    [window orderFront: nil];
    [controller setPreferredContentSize: NSMakeSize(250, 150)];
    CHECK_SIZE(window, 400, 300);
    CHECK(NSEqualSizes([[controller view] frame].size, NSMakeSize(300, 200)));
    done(window);
}

// A tab view shows each tab in its own size, with and without an NSTabViewController.
static void test_tab_view(BOOL content) {
    NSViewController *a = makeController(@"A", 200, 100), *b = makeController(@"B", 600, 500);
    NSTabView *tabView = [[[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [tabView setTabViewType: NSNoTabsNoBorder];
    [tabView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    for (NSViewController *controller in [NSArray arrayWithObjects: a, b, nil]) {
        NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier: [controller title]] autorelease];
        [item setView: [controller view]];
        [tabView addTabViewItem: item];
    }
    NSWindow *window = makeWindow();
    if (content)
        [window setContentView: tabView];
    else
        [[window contentView] addSubview: tabView];
    [window orderFront: nil];
    CHECK_SIZE(window, 200, 100);
    [tabView selectTabViewItemAtIndex: 1];
    CHECK_SIZE(window, 600, 500);
    CHECK(NSEqualSizes([[b view] frame].size, NSMakeSize(600, 500)));
    CHECK([[b view] autoresizingMask] == (NSViewWidthSizable | NSViewHeightSizable));
    [tabView selectTabViewItemAtIndex: 0];
    CHECK_SIZE(window, 200, 100);
    done(window);
}

static void test_tab_view_controller(void) {
    NSTabViewController *tabs = [[[NSTabViewController alloc] init] autorelease];
    [tabs setTabStyle: NSTabViewControllerTabStyleUnspecified];
    for (NSViewController *controller in [NSArray arrayWithObjects: makeController(@"A", 200, 100), makeController(@"B", 600, 500),
                                                                    makeController(@"none", 0, 0), nil])
        [tabs addTabViewItem: [NSTabViewItem tabViewItemWithViewController: controller]];
    NSWindow *window = makeWindow();
    [window setContentViewController: tabs];
    [window orderFront: nil];
    CHECK_SIZE(window, 200, 100);
    [tabs setSelectedTabViewItemIndex: 1];
    CHECK_SIZE(window, 600, 500);
    // A tab without a preferred size leaves the window as it is.
    [tabs setSelectedTabViewItemIndex: 2];
    CHECK_SIZE(window, 600, 500);
    [tabs setSelectedTabViewItemIndex: 0];
    CHECK_SIZE(window, 200, 100);
    done(window);
}

// Zoomed and in a split view the preferred size stays, too.
static void test_kept(void) {
    NSViewController *a = makeController(@"a", 150, 200), *b = makeController(@"b", 200, 200);
    NSWindow *window = makeWindow();
    [window setContentViewController: a];
    [window orderFront: nil];
    CHECK_SIZE(window, 150, 200);
    [window zoom: nil];
    CHECK_SIZE(window, 150, 200);
    done(window);

    a = makeController(@"a", 150, 200);
    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [split setVertical: YES];
    [split setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [split addSubview: [a view]];
    [split addSubview: [b view]];
    [split adjustSubviews];
    window = makeWindow();
    [window setContentView: split];
    [window orderFront: nil];
    CHECK_SIZE(window, 350 + [split dividerThickness], 200);
    [split setPosition: 90 ofDividerAtIndex: 0];
    CHECK_SIZE(window, 350 + [split dividerThickness], 200);
    CHECK([[a view] frame].size.width == 150 && [[b view] frame].size.width == 200);
    done(window);
}

@interface OwnSize : NSViewController
@end
@implementation OwnSize
- (NSSize) preferredContentSize {
    return NSMakeSize(260, 160);
}
@end

// Selects its second tab only when it is about to be shown.
@interface LateTab : NSViewController {
@public
    NSTabView *tabView;
}
@end
@implementation LateTab
- (void) viewWillAppear {
    [super viewWillAppear];
    [tabView selectTabViewItemAtIndex: 1];
}
@end

static void test_controllers(void) {
    NSTabView *tabView = [[[NSTabView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)] autorelease];
    [tabView setTabViewType: NSNoTabsNoBorder];
    NSViewController *a = makeController(@"A", 200, 100), *b = makeController(@"B", 600, 500);
    for (NSViewController *tab in [NSArray arrayWithObjects: a, b, nil]) {
        NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier: [tab title]] autorelease];
        [item setView: [tab view]];
        [tabView addTabViewItem: item];
    }
    LateTab *late = [[[LateTab alloc] init] autorelease];
    late->tabView = tabView;
    [late setView: tabView];
    NSWindow *lateWindow = makeWindow();
    [lateWindow setContentViewController: late];
    [lateWindow orderFront: nil];
    CHECK_SIZE(lateWindow, 600, 500);
    done(lateWindow);

    // A subclass may answer the size itself.
    NSViewController *controller = [[[OwnSize alloc] init] autorelease];
    [controller setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease]];
    NSWindow *window = makeWindow();
    [window setContentViewController: controller];
    [window orderFront: nil];
    CHECK_SIZE(window, 260, 160);
    done(window);

    // Another controller that is given the same view does not change its size.
    controller = makeController(@"first", 250, 150);
    NSViewController *second = makeController(@"second", 350, 250);
    window = makeWindow();
    [window setContentViewController: controller];
    [window orderFront: nil];
    CHECK_SIZE(window, 250, 150);
    [second setView: [controller view]];
    CHECK_SIZE(window, 250, 150);
    done(window);
}

// The popover is centred above its anchor, also after its content asked for another size.
static void test_popover(void) {
    NSViewController *controller = makeController(@"popover", 220, 120);
    NSWindow *window = makeWindow();
    [window orderFront: nil];
    NSPopover *popover = [[[NSPopover alloc] init] autorelease];
    [popover setAnimates: NO];
    [popover setContentViewController: controller];
    CHECK(NSEqualSizes([popover contentSize], NSZeroSize));
    [popover showRelativeToRect: NSMakeRect(190, 100, 20, 20) ofView: [window contentView] preferredEdge: NSMaxYEdge];
    NSRect anchor = [window convertRectToScreen: NSMakeRect(190, 100, 20, 20)];
    for (int i = 0; i < 2; i++) {
        NSSize size = i == 0 ? NSMakeSize(220, 120) : NSMakeSize(320, 180);
        [controller setPreferredContentSize: size];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
        NSView *view = [controller view];
        NSRect frame = [[view window] convertRectToScreen: [view convertRect: [view bounds] toView: nil]];
        CHECK(NSEqualSizes(frame.size, size));
        CHECK(NSEqualSizes([popover contentSize], size));
        CHECK(NSMidX(frame) == NSMidX(anchor));
        CHECK(NSMinY(frame) >= NSMaxY(anchor) && NSMinY(frame) < NSMaxY(anchor) + 20); // macOS draws an arrow there
    }
    [popover setContentSize: NSMakeSize(150, 90)];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
    CHECK(NSEqualSizes([popover contentSize], NSMakeSize(320, 180)));
    [popover close];
    done(window);
}

static void test_title(void) {
    NSViewController *controller = makeController(nil, 0, 0);
    NSWindow *window = [[NSWindow windowWithContentViewController: controller] retain];
    [window setReleasedWhenClosed: NO];
    CHECK([[window title] isEqual: @"Untitled"]);
    [controller setTitle: @"one"];
    CHECK([[window title] isEqual: @"one"]);
    [window setTitle: @"mine"];
    CHECK([[window title] isEqual: @"mine"] && [[controller title] isEqual: @"one"]);
    [controller setTitle: @"two"];
    CHECK([[window title] isEqual: @"two"]);
    [controller setTitle: nil];
    CHECK([[window title] isEqual: @"Untitled"]);
    [controller setTitle: @"three"];
    [window setContentViewController: controller];
    CHECK([window infoForBinding: NSTitleBinding] != nil);

    // Another controller ends it, and does not start it again.
    NSViewController *other = makeController(@"other", 0, 0);
    [window setContentViewController: other];
    [controller setTitle: @"four"];
    [other setTitle: @"other two"];
    CHECK([[window title] isEqual: @"three"]);
    [window release];

    // So does another content view, which also ends the controller.
    window = [[NSWindow windowWithContentViewController: controller] retain];
    [window setReleasedWhenClosed: NO];
    [window setContentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease]];
    CHECK([window contentViewController] == nil);
    [controller setTitle: @"four and a half"];
    CHECK([[window title] isEqual: @"four"]);
    [window release];

    // The controller outlives its window.
    @autoreleasepool {
        window = [[NSWindow windowWithContentViewController: controller] retain];
        [window setReleasedWhenClosed: NO];
        [window release];
    }
    [controller setTitle: @"five"];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_plain();
        test_content_wins(NSLayoutPriorityRequired, 400);
        test_content_wins(NSLayoutPriorityDefaultHigh, 400);
        test_content_wins(490, 200);
        test_other_view();
        test_tab_view(YES);
        test_tab_view(NO);
        test_tab_view_controller();
        test_kept();
        test_controllers();
        test_popover();
        test_title();
    }
    if (failures) { fprintf(stderr, "%d failure(s)\n", failures); return 1; }
    printf("PASS\n");
    return 0;
}
