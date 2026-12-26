/*
 * The tab bar of a window tab group: where it is, what it takes from the window
 * and what a click in it does. Expected values are from macOS 15.8 (black-box),
 * relative to the lone window's frames: title bar heights differ.
 */
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static const CGFloat bar = 28;
static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// Wide enough for three tabs side by side: macOS stacks tabs below 120 points.
static NSWindow *makeWindow(NSString *title, NSWindowStyleMask mask)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 600, 200)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskResizable | mask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTitle:title];
    [window setTabbingIdentifier:@"Bar"];
    return window;
}

static CGFloat contentHeight(NSWindow *window)
{
    return NSHeight([[window contentView] frame]);
}

// The bar, found where it has to be: just above the content layout rect.
static NSView *barOf(NSWindow *window)
{
    NSView *frameView = [[window contentView] superview];
    NSRect layout = [window contentLayoutRect];
    NSView *view = [frameView hitTest:NSMakePoint(NSMidX(layout), NSMaxY(layout) + bar / 2)];

    while (view != nil && ![[view accessibilityRole] isEqual:NSAccessibilityTabGroupRole])
        view = [view superview];
    return view;
}

static NSRect barFrame(NSWindow *window)
{
    NSView *view = barOf(window);
    return view == nil ? NSZeroRect : [view convertRect:[view bounds] toView:nil];
}

static NSPoint tabMiddle(NSWindow *window, int index)
{
    NSRect frame = barFrame(window);
    return NSMakePoint(NSMinX(frame) + NSWidth(frame) * (index + 0.5) / 3, NSMidY(frame));
}

static void click(NSWindow *window, NSPoint down, NSPoint up)
{
    for (int i = 0; i < 2; i++)
        [window sendEvent:[NSEvent mouseEventWithType:i ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown
                                             location:i ? up : down
                                        modifierFlags:0
                                            timestamp:0
                                         windowNumber:[window windowNumber]
                                              context:nil
                                          eventNumber:0
                                           clickCount:1
                                             pressure:i ? 0 : 1]];
}

static void checkGeometry(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    NSRect frame = [a frame], layout = [a contentLayoutRect];
    CGFloat height = contentHeight(a);
    NSUInteger views = [[[[a contentView] superview] subviews] count];

    [a tabGroup];
    expect([[[[a contentView] superview] subviews] count] == views && contentHeight(a) == height && ![[a tabGroup] isTabBarVisible],
           "a window that has no other tab has no bar and keeps its views and content");

    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a addTabbedWindow:c ordered:NSWindowAbove];
    expect([[a tabGroup] isTabBarVisible] && NSEqualRects([a frame], frame), "a group of three shows a bar in the same frame");
    expect(contentHeight(a) == height - bar && contentHeight(b) == height - bar && contentHeight(c) == height - bar,
           "the bar takes 28 points of every member's content, also of a hidden tab's");
    expect(NSHeight([a contentLayoutRect]) == NSHeight(layout) - bar &&
               NSEqualRects([a frameRectForContentRect:[a contentRectForFrameRect:frame]], frame),
           "contentLayoutRect excludes the bar and the rect conversions include it");
    expect(NSHeight(barFrame(a)) == bar && NSMinY(barFrame(a)) == NSMaxY([[a contentView] frame]),
           "the bar is 28 high, directly above the content");

    [[a tabGroup] removeWindow:b];
    [[a tabGroup] removeWindow:c];
    expect(![[a tabGroup] isTabBarVisible] && contentHeight(a) == height &&
               [[[[a contentView] superview] subviews] count] == views,
           "a group back to one window has no bar");
}

static void checkClicks(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a addTabbedWindow:c ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    // The order of the tabs is not assumed.
    NSArray *tabs = [[a tabGroup] windows];
    NSRect frame = [a frame];

    click(a, tabMiddle(a, 1), tabMiddle(a, 2));
    NSWindow *second = [tabs objectAtIndex:1];
    expect([[a tabGroup] selectedWindow] == second && [second isVisible],
           "a press selects its tab, also when released over another one");
    expect(NSEqualRects([second frame], frame), "a click in the bar does not move the window");
    click(second, tabMiddle(second, 2), tabMiddle(second, 2));
    expect([[a tabGroup] selectedWindow] == [tabs objectAtIndex:2], "and so does a click in the newly shown bar");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        [NSApp activateIgnoringOtherApps:YES];
        checkGeometry();
        checkClicks();
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
