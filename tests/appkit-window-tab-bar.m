/*
 * The tab bar of a window tab group: where it is and what it takes from
 * the window. Expected values are from macOS 15.8 (black-box),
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

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkGeometry();
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
