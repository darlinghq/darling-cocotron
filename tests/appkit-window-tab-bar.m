/*
 * The tab bar of a window tab group: where it is, what it takes from the window
 * and what a click in it does. Expected values are from macOS 15.8 (black-box),
 * relative to the lone window's frames: title bar heights differ.
 */
// CFLAGS: -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static const CGFloat bar = 28;
static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// For what is Darling's own, as in appkit-focus-ring.m.
static BOOL onDarling(void)
{
    return access("/Volumes/SystemRoot", F_OK) == 0;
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

// macOS finishes a change of tabs, toolbar or drawing in later event passes.
static void settle(void)
{
    if (onDarling())
        return;
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:0.4];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES]) != nil)
        [NSApp sendEvent:event];
}

static NSEvent *mouseEvent(NSWindow *window, NSEventType type, NSPoint point)
{
    return [NSEvent mouseEventWithType:type
                              location:point
                         modifierFlags:0
                             timestamp:0
                          windowNumber:[window windowNumber]
                               context:nil
                           eventNumber:0
                            clickCount:1
                              pressure:type == NSEventTypeLeftMouseDown ? 1 : 0];
}

static void click(NSWindow *window, NSPoint down, NSPoint up)
{
    // macOS waits for the release in the queue while it handles the press.
    if (!onDarling())
        [NSApp postEvent:mouseEvent(window, NSEventTypeLeftMouseUp, up) atStart:NO];
    [window sendEvent:mouseEvent(window, NSEventTypeLeftMouseDown, down)];
    if (onDarling())
        [window sendEvent:mouseEvent(window, NSEventTypeLeftMouseUp, up)];
    settle();
}

static void cross(NSWindow *window, NSEventType type, NSPoint point)
{
    [window sendEvent:[NSEvent enterExitEventWithType:type
                                             location:point
                                        modifierFlags:0
                                            timestamp:0
                                         windowNumber:[window windowNumber]
                                              context:nil
                                          eventNumber:0
                                       trackingNumber:0
                                             userData:NULL]];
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

static void checkSizes(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    [a setContentMinSize:NSMakeSize(120, 90)];
    CGFloat minHeight = [a minSize].height, chrome = NSHeight([a frameRectForContentRect:NSZeroRect]);
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a addTabbedWindow:c ordered:NSWindowAbove];
    expect(NSHeight([a frameRectForContentRect:NSZeroRect]) == chrome + bar && [a minSize].height == minHeight + bar &&
               [a contentMinSize].height == 90,
           "the minimum frame grows by the bar, the minimum content stays");
    expect(!onDarling() || [[barOf(a) accessibilityLabel] isEqual:@"Window tabs: 3"], "the bar's accessibility label counts the tabs");

    [a setContentSize:NSMakeSize(360, 240)];
    expect(contentHeight(a) == 240 && NSHeight([a frame]) == 240 + chrome + bar, "setContentSize: keeps the content size");
    expect(NSWidth(barFrame(a)) == 360 && NSHeight(barFrame(a)) == bar && NSMinY(barFrame(a)) == 240,
           "the bar follows a resize and stays on top");

    NSView *content = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [a setContentView:content];
    expect(contentHeight(a) == 240 && barOf(a) != nil, "a later content view goes below the bar");
    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    [controller setView:[[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 320, 180)] autorelease]];
    [a setContentViewController:controller];
    expect(contentHeight(a) == 180 && NSHeight([a frame]) == 180 + chrome + bar,
           "a content view controller's view keeps its size and the frame follows");

    [[a tabGroup] removeWindow:b];
    expect(contentHeight(b) == NSHeight([b frame]) - chrome && barOf(b) == nil, "the window that left has no bar");
}

static void checkClicks(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a addTabbedWindow:c ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    settle();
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

static void checkFullSize(void)
{
    NSWindow *a = makeWindow(@"F", NSWindowStyleMaskFullSizeContentView),
             *b = makeWindow(@"G", NSWindowStyleMaskFullSizeContentView);
    NSRect content = [[a contentView] frame], layout = [a contentLayoutRect];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    expect(NSEqualRects([[a contentView] frame], content) && NSEqualRects([a contentRectForFrameRect:[a frame]], [a frame]),
           "a full-size content view keeps the whole frame, and the conversions stay the identity");
    expect(NSHeight([a contentLayoutRect]) == NSHeight(layout) - bar && NSHeight(barFrame(a)) == bar,
           "its layout rect loses the bar, which is over the content");
    [a setContentView:[[[NSView alloc] initWithFrame:NSZeroRect] autorelease]];
    expect(NSHeight(barFrame(a)) == bar, "the bar stays over a later full-size content view");
    if (!onDarling())
        return;
    // The title area that holds the buttons here is 22 points high.
    [a setTitlebarAppearsTransparent:YES];
    expect(NSMaxY(barFrame(a)) == NSHeight([a frame]) - 22 && NSHeight([a contentLayoutRect]) == NSHeight(layout) - 22 - bar,
           "under a transparent title bar the bar leaves the buttons their area");
    [a setTitlebarAppearsTransparent:NO];
    expect(NSMaxY(barFrame(a)) == NSHeight([a frame]), "and goes back up when the title bar is drawn again");
    [[a contentView] setWantsLayer:YES];
    [a makeKeyAndOrderFront:nil];
    [a display];
    expect([barOf(a) layer] != nil, "over layer-backed content the bar has a layer, so it is not covered");
}

// Whether the bar is there, 28 high and directly above a content view of this height.
static BOOL barOnContent(NSWindow *window, CGFloat height)
{
    NSRect frame = barFrame(window);
    return contentHeight(window) == height && NSHeight(frame) == bar && NSMinY(frame) == NSMaxY([[window contentView] frame]);
}

static void checkToolbar(void)
{
    NSWindow *t = makeWindow(@"T", 0), *u = makeWindow(@"U", 0);
    [t addTabbedWindow:u ordered:NSWindowAbove];
    CGFloat height = contentHeight(t);
    [t setTitlebarAppearsTransparent:YES];
    [t setTitleVisibility:NSWindowTitleHidden];
    settle();
    expect(barOnContent(t, height), "a title visibility change leaves the bar on the content");
    // macOS also gives the content the bar's 28 points back when a toolbar is set; not copied.
    if (!onDarling())
        return;
    [t setToolbar:[[[NSToolbar alloc] initWithIdentifier:@"One"] autorelease]];
    expect(barOnContent(t, height), "a toolbar set while tabbed goes above the bar");
    [t setToolbar:[[[NSToolbar alloc] initWithIdentifier:@"Two"] autorelease]];
    for (NSView *view in [[[t contentView] superview] subviews]) {
        if ([view isKindOfClass:NSClassFromString(@"NSToolbarView")])
            expect(NSMinY([view frame]) == NSMaxY(barFrame(t)), "a replaced toolbar sits on the bar");
    }
    [t setToolbar:nil];
    expect(barOnContent(t, height), "a toolbar removed while tabbed leaves the bar on the content");
}

static CGFloat sheetTop(NSWindow *window)
{
    NSWindow *sheet = makeWindow(@"Sheet", 0);
    [sheet setTabbingMode:NSWindowTabbingModeDisallowed];
    [window beginSheet:sheet completionHandler:^(NSModalResponse response) {}];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
    CGFloat top = NSMaxY([sheet frame]) - NSMaxY([window frame]);
    [window endSheet:sheet];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
    return top;
}

static NSBitmapImageRep *render(NSView *view)
{
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:[view bounds]];
    [view cacheDisplayInRect:[view bounds] toBitmapImageRep:rep];
    return rep;
}

// Brightness near the left edge of a tab of three, clear of its title.
static CGFloat shade(NSBitmapImageRep *rep, int index)
{
    NSColor *color = [rep colorAtX:[rep pixelsWide] * index / 3 + [rep pixelsWide] / 30 y:[rep pixelsHigh] / 2];
    return [[color colorUsingColorSpaceName:NSDeviceRGBColorSpace] brightnessComponent];
}

static BOOL sameTab(NSBitmapImageRep *one, NSBitmapImageRep *other, int index)
{
    for (NSInteger x = [one pixelsWide] * index / 3; x < [one pixelsWide] * (index + 1) / 3; x++) {
        for (NSInteger y = 0; y < [one pixelsHigh]; y++) {
            if (![[one colorAtX:x y:y] isEqual:[other colorAtX:x y:y]])
                return NO;
        }
    }
    return YES;
}

static void checkDrawing(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    [a makeKeyAndOrderFront:nil];
    CGFloat loneSheet = sheetTop(a);
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a addTabbedWindow:c ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    NSArray *tabs = [[a tabGroup] windows];
    if (onDarling())
        expect(sheetTop(a) == loneSheet - bar, "a sheet hangs below the tab bar");

    // A dark bar does not render into a bitmap on macOS.
    for (NSNumber *dark in onDarling() ? @[ @NO, @YES ] : @[ @NO ]) {
        for (NSWindow *window in tabs)
            [window setAppearance:[NSAppearance appearanceNamed:[dark boolValue] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
        settle();
        NSBitmapImageRep *first = render(barOf(a));
        expect(shade(first, 0) > shade(first, 1) && shade(first, 0) > shade(first, 2),
               [dark boolValue] ? "the selected tab is the lighter one in dark appearance" : "the selected tab is the lighter one");
    }

    NSWindow *second = [tabs objectAtIndex:1];
    NSBitmapImageRep *before = render(barOf(a));
    [second setTitle:[@"" stringByPaddingToLength:200 withString:@"long title " startingAtIndex:0]];
    settle();
    NSBitmapImageRep *after = render(barOf(a));
    expect(sameTab(before, after, 0) && sameTab(before, after, 2), "a long title stays in its own tab");

    if (!onDarling())
        return;
    // The bar of a tab that is neither selected before nor after: only the group touches it.
    NSView *other = barOf([tabs objectAtIndex:2]);
    [other setNeedsDisplay:NO];
    expect(![other needsDisplay], "a bar can be marked as drawn");
    [second setTitle:@"Other"];
    expect([other needsDisplay], "a changed window title is redrawn");
    [other setNeedsDisplay:NO];
    [[second tab] setTitle:@"Tab's own"];
    expect([other needsDisplay], "a changed tab title is redrawn");
    [other setNeedsDisplay:NO];
    [[a tabGroup] setSelectedWindow:second];
    expect([other needsDisplay], "a changed selection is redrawn");
}

// The tool tips of the tabs, in no order.
static void collectToolTips(NSView *view, NSMutableArray *tips)
{
    if (onDarling()) {
        for (NSTrackingArea *area in [view trackingAreas])
            if ([[area owner] isKindOfClass:[NSString class]])
                [tips addObject:[area owner]];
        return;
    }
    if ([[view accessibilityRole] isEqual:NSAccessibilityRadioButtonRole] && [view toolTip] != nil)
        [tips addObject:[view toolTip]];
    for (NSView *subview in [view subviews])
        collectToolTips(subview, tips);
}

static BOOL hasToolTips(NSWindow *window, NSString *one, NSString *two)
{
    NSMutableArray *tips = [NSMutableArray array];
    collectToolTips(barOf(window), tips);
    return [tips count] == 2 && [tips containsObject:one] && [tips containsObject:two];
}

// Pixels between two fractions of the width of the bar that are at least this much more red than blue.
static int redBetween(NSWindow *window, CGFloat from, CGFloat to, CGFloat much)
{
    NSBitmapImageRep *rep = render(barOf(window));
    int red = 0;
    for (NSInteger x = from * [rep pixelsWide]; x < (NSInteger) (to * [rep pixelsWide]); x++) {
        for (NSInteger y = 0; y < [rep pixelsHigh]; y++) {
            NSColor *color = [[rep colorAtX:x y:y] colorUsingColorSpace:[NSColorSpace deviceRGBColorSpace]];
            red += [color redComponent] > [color blueComponent] + much;
        }
    }
    return red;
}

// In the left or right half.
static int redPixels(NSWindow *window, int half, CGFloat much)
{
    return redBetween(window, half / 2.0, (half + 1) / 2.0, much);
}

static void checkOwnLook(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0);
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    int half = [[[a tabGroup] windows] objectAtIndex:1] == b;
    settle();
    expect(hasToolTips(a, @"A", @"B") && redPixels(a, half, 0.1) == 0, "a tab's tool tip is its title");
    [[b tab] setToolTip:@"own tip"];
    NSDictionary *look = [NSDictionary dictionaryWithObjectsAndKeys:[NSColor redColor], NSForegroundColorAttributeName,
                                                                    [NSFont systemFontOfSize:12], NSFontAttributeName, nil];
    [[b tab] setAttributedTitle:[[[NSAttributedString alloc] initWithString:@"RED" attributes:look] autorelease]];
    settle();
    expect(hasToolTips(a, @"A", @"own tip"), "or its own");
    expect(redPixels(a, half, 0.15) > 0 && redPixels(a, half, 0.6) == 0 && redPixels(a, !half, 0.1) == 0,
           "an attributed title is drawn in its own colour, in its tab, pale while that is not selected");
    [[a tabGroup] setSelectedWindow:b];
    settle();
    expect(redPixels(b, half, 0.6) > 0, "and in full once it is");
    [[a tabGroup] setSelectedWindow:a];
    if (onDarling()) {
        [a setContentSize:NSMakeSize(400, 172)];
        CGFloat covered = 0;
        for (NSTrackingArea *area in [barOf(a) trackingAreas])
            covered += [[area owner] isKindOfClass:[NSString class]] ? NSWidth([area rect]) : 0;
        expect(covered == 400, "the tool tips follow the width of the tabs");
    }
}

// Takes the other window out of the group when it comes into a bar.
@interface LeavingView : NSView {
  @public
    NSWindow *leaves;
}
@end
@implementation LeavingView
- (void)viewDidMoveToWindow
{
    NSWindow *window = leaves;
    leaves = nil;
    if ([self window] != nil)
        [[window tabGroup] removeWindow:window];
}
@end

static NSView *makeAccessory(Class class, CGFloat width)
{
    NSView *view = [[[class alloc] initWithFrame:NSMakeRect(0, 0, width, 14)] autorelease];
    [[[view widthAnchor] constraintEqualToConstant:width] setActive:YES];
    [[[view heightAnchor] constraintEqualToConstant:14] setActive:YES];
    return view;
}

// Whether the view is in the bar of the window, at the trailing end of a tab that ends at this x.
static BOOL accessoryIn(NSView *view, NSWindow *window, CGFloat end)
{
    NSRect rect = [view convertRect:[view bounds] toView:nil], frame = barFrame(window);
    return [view window] == window && fabs(NSMaxX(rect) - (end - 4)) <= 1 && NSWidth(rect) == 30 && NSHeight(rect) == 14 &&
           NSMidY(rect) == NSMidY(frame);
}

static void checkAccessory(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0);
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    settle();
    NSView *one = makeAccessory([NSView class], 30), *two = makeAccessory([NSView class], 30);
    [[a tab] setAccessoryView:one];
    [[b tab] setAccessoryView:two];
    settle();
    [a layoutIfNeeded];
    expect(accessoryIn(one, a, 300) && accessoryIn(two, a, 600), "the bar that shows has the accessory views of all tabs");
    [[a tabGroup] setSelectedWindow:b];
    settle();
    [b layoutIfNeeded];
    expect(accessoryIn(one, b, 300) && accessoryIn(two, b, 600), "they move to the bar of the next selected window");
    [[b tab] setAccessoryView:nil];
    settle();
    expect([two window] == nil && accessoryIn(one, b, 300), "a view taken from its tab leaves the bar");
    if (onDarling()) {
        [b setContentSize:NSMakeSize(400, 172)];
        expect(accessoryIn(one, b, 200), "a view follows the end of its tab");
        [b setContentSize:NSMakeSize(100, 172)];
        expect([one window] == nil, "and is not in a tab without room for it");
        [b setContentSize:NSMakeSize(600, 172)];
        expect(accessoryIn(one, b, 300), "until there is room again");
    }
    NSDictionary *look = [NSDictionary dictionaryWithObjectsAndKeys:[NSColor redColor], NSForegroundColorAttributeName,
                                                                    [NSFont systemFontOfSize:12], NSFontAttributeName, nil];
    NSString *title = [@"" stringByPaddingToLength:80 withString:@"RED " startingAtIndex:0];
    [[b tab] setAttributedTitle:[[[NSAttributedString alloc] initWithString:title attributes:look] autorelease]];
    settle();
    expect(redBetween(b, 0.8, 1, 0.4) > 0, "a long title fills its tab");
    [[b tab] setAccessoryView:makeAccessory([NSView class], 120)];
    settle();
    [b layoutIfNeeded];
    expect(redBetween(b, 0.5, 0.79, 0.4) > 0 && redBetween(b, 0.8, 1, 0.1) == 0, "and makes room for the accessory view");
    [[a tabGroup] removeWindow:a];
    settle();
    expect([one window] == nil, "the view of a window without a bar is in none");
    if (onDarling()) {
        NSWindow *c = makeWindow(@"C", 0), *d = makeWindow(@"D", 0);
        [c makeKeyAndOrderFront:nil];
        [c addTabbedWindow:d ordered:NSWindowAbove];
        [[c tabGroup] setSelectedWindow:c];
        LeavingView *view = (LeavingView *)makeAccessory([LeavingView class], 30);
        view->leaves = d;
        @autoreleasepool {
            [[c tab] setAccessoryView:view];
        }
        expect(view->leaves == nil && [view window] == nil && barOf(c) == nil, "a view may remove the bar it comes into");
    }
}

static void checkRemovalDuringLayout(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0);
    // Another size, so that joining resizes it before it has a bar.
    [b setContentSize:NSMakeSize(400, 260)];
    CGFloat height = contentHeight(a), chrome = NSHeight([b frame]) - contentHeight(b);
    __block BOOL removed = NO;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSViewFrameDidChangeNotification
                                                                    object:[a contentView]
                                                                     queue:nil
                                                                usingBlock:^(NSNotification *note) {
        if (removed)
            return;
        removed = YES;
        [[a tabGroup] removeWindow:b];
    }];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    expect(removed && ![[a tabGroup] isTabBarVisible] && contentHeight(a) == height &&
               contentHeight(b) == NSHeight([b frame]) - chrome && barOf(a) == nil && barOf(b) == nil,
           "a window removed while the bars are laid out leaves neither window with one");
}

// The items are validated as a menu about to be shown does it: "1" for enabled.
static BOOL enabledStates(NSWindow *window, NSString *expected)
{
    SEL actions[] = { @selector(toggleTabBar:), @selector(moveTabToNewWindow:), @selector(toggleTabOverview:),
                      @selector(mergeAllWindows:) };
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"View"] autorelease];
    for (int i = 0; i < 4; i++)
        [[menu addItemWithTitle:@"" action:actions[i] keyEquivalent:@""] setTarget:window];
    [menu update];
    NSMutableString *states = [NSMutableString string];
    for (NSMenuItem *item in [menu itemArray])
        [states appendString:[item isEnabled] ? @"1" : @"0"];
    return [states isEqual:expected];
}

// The title of a toggleTabBar: item after validation.
static NSString *toggleTitle(NSWindow *window, NSString *title)
{
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"View"] autorelease];
    NSMenuItem *item = [menu addItemWithTitle:title action:@selector(toggleTabBar:) keyEquivalent:@""];
    [item setTarget:window];
    [menu update];
    return [item title];
}

static void checkToggle(void)
{
    // Only these windows are open, so that there is nothing else to merge.
    for (NSWindow *window in [NSArray arrayWithArray:[NSApp windows]])
        [window close];
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0);
    // Before any window is shown, so that there is nothing to merge.
    NSWindow *d = makeWindow(@"D", 0);
    [d setTabbingMode:NSWindowTabbingModeDisallowed];
    CGFloat disallowed = contentHeight(d);
    expect(enabledStates(d, @"0000"), "a window that disallows tabbing cannot toggle a tab bar");
    [d toggleTabBar:nil];
    expect(![[d tabGroup] isTabBarVisible] && contentHeight(d) == disallowed && barOf(d) == nil,
           "and gets no bar");

    [a makeKeyAndOrderFront:nil];
    NSRect frame = [a frame];
    CGFloat height = contentHeight(a);

    expect(enabledStates(a, @"1000"), "a lone window can only show its tab bar");
    [a toggleTabBar:nil];
    // The label of a bar with one tab was not measured.
    expect([[a tabGroup] isTabBarVisible] && NSEqualRects([a frame], frame) && barOnContent(a, height - bar) &&
               (!onDarling() || [[barOf(a) accessibilityLabel] isEqual:@"Window tabs: 1"]),
           "toggleTabBar: shows the bar of a lone window in the same frame");
    expect(enabledStates(a, @"1000"), "and can hide it again");
    expect([toggleTitle(a, @"Show Tab Bar") isEqual:@"Hide Tab Bar"] && [toggleTitle(a, @"Tabs") isEqual:@"Tabs"],
           "the standard title turns to Hide Tab Bar, another title is kept");
    [a toggleTabBar:nil];
    expect(![[a tabGroup] isTabBarVisible] && contentHeight(a) == height && barOf(a) == nil, "toggleTabBar: hides it");
    expect([toggleTitle(a, @"Hide Tab Bar") isEqual:@"Show Tab Bar"], "the title turns back with the bar hidden");

    [b makeKeyAndOrderFront:nil];
    expect(enabledStates(a, @"1001"), "another window can be merged");
    [a toggleTabBar:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a toggleTabBar:nil];
    expect([[a tabGroup] isTabBarVisible] && barOnContent([[a tabGroup] selectedWindow], height - bar),
           "with two tabs toggleTabBar: does nothing");
    expect(enabledStates(a, @"0110"), "with two tabs the bar stays and a tab can be moved out");
    [[a tabGroup] removeWindow:b];
    expect(![[a tabGroup] isTabBarVisible] && contentHeight(a) == height, "back at one window a toggled bar is gone");
    [b close];

    [a toggleTabBar:nil];
    NSWindowTabGroup *left = [a tabGroup];
    NSWindow *c = makeWindow(@"C", 0);
    [c addTabbedWindow:a ordered:NSWindowAbove];
    if (onDarling())
        expect(![left isTabBarVisible], "a group left empty shows no bar");
}

@interface Asked : NSObject <NSWindowDelegate> {
@public
    int count;
    BOOL refuses;
    NSWindow *sheet;
}
@end
@implementation Asked
- (BOOL)windowShouldClose:(NSWindow *)window
{
    count++;
    if (sheet != nil) {
        [window beginSheet:sheet completionHandler:^(NSModalResponse response) {}];
        return NO;
    }
    return !refuses;
}
@end

// The middle of the close button of a tab: 16 wide, 5 from the tab's leading edge.
static NSPoint closeMiddle(NSWindow *window, int index, int tabs)
{
    NSRect frame = barFrame(window);
    return NSMakePoint(NSMinX(frame) + floor(NSWidth(frame) * index / tabs) + 13, NSMidY(frame));
}

// Whether that button's area looks the same in the bar now as in an earlier render.
static BOOL sameButton(NSWindow *window, NSBitmapImageRep *earlier, int index, int tabs)
{
    NSView *view = barOf(window);
    NSBitmapImageRep *now = render(view);
    CGFloat scale = [now pixelsWide] / NSWidth([view bounds]);
    CGFloat left = floor(NSWidth([view bounds]) * index / tabs) + 5;
    for (NSInteger x = left * scale; x < (left + 16) * scale; x++) {
        for (NSInteger y = 6 * scale; y < 22 * scale; y++) {
            if (![[now colorAtX:x y:y] isEqual:[earlier colorAtX:x y:y]])
                return NO;
        }
    }
    return YES;
}

// The window system tells of a new key window in an event.
static BOOL becomesKey(NSWindow *window)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:2];
    NSEvent *event;
    while (![window isKeyWindow] &&
           (event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES]) != nil)
        [NSApp sendEvent:event];
    return [window isKeyWindow];
}

static void press(NSWindow *window, NSString *character, NSEventModifierFlags flags)
{
    [NSApp sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown
                                      location:NSZeroPoint
                                 modifierFlags:flags
                                     timestamp:[[NSProcessInfo processInfo] systemUptime]
                                  windowNumber:[window windowNumber]
                                       context:nil
                                    characters:character
                   charactersIgnoringModifiers:character
                                     isARepeat:NO
                                       keyCode:[character isEqual:@"}"] ? 30 : 33]];
}

static void checkSwitching(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    [NSApp activateIgnoringOtherApps:YES];
    NSEventModifierFlags chord = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [b addTabbedWindow:c ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    expect(becomesKey(a), "the first of three tabs has the keys");
    [b selectNextTab:nil];
    expect([[a tabGroup] selectedWindow] == a, "selectNextTab: does nothing in a tab without the keys");
    [a selectNextTab:nil];
    expect([[a tabGroup] selectedWindow] == b && becomesKey(b), "selectNextTab: shows the next tab, which takes the keys");
    [b selectPreviousTab:nil];
    expect([[a tabGroup] selectedWindow] == a && becomesKey(a), "selectPreviousTab: goes back");
    [a selectPreviousTab:nil];
    expect([[a tabGroup] selectedWindow] == c && becomesKey(c), "before the first tab comes the last");
    press(c, @"}", chord);
    expect([[a tabGroup] selectedWindow] == a && becomesKey(a), "Shift-Command-] goes on, after the last tab to the first");
    press(a, @"}", chord);
    expect([[a tabGroup] selectedWindow] == b && becomesKey(b), "and to the next");
    press(b, @"{", chord);
    expect([[a tabGroup] selectedWindow] == a && becomesKey(a), "Shift-Command-[ goes back");
    press(a, @"}", chord | NSEventModifierFlagOption);
    expect([[a tabGroup] selectedWindow] == a, "not with Option");
    press(a, @"}", NSEventModifierFlagCommand);
    expect([[a tabGroup] selectedWindow] == a, "not without Shift");
    press(a, @"]", NSEventModifierFlagCommand);
    expect([[a tabGroup] selectedWindow] == a, "not for the plain bracket");
    NSMenu *had = [[[NSApp mainMenu] retain] autorelease], *bar = [[[NSMenu alloc] init] autorelease], *menu = [[[NSMenu alloc] init] autorelease];
    [[bar addItemWithTitle:@"Menu" action:NULL keyEquivalent:@""] setSubmenu:menu];
    [[menu addItemWithTitle:@"Mine" action:@selector(performZoom:) keyEquivalent:@"}"] setKeyEquivalentModifierMask:NSEventModifierFlagCommand];
    [NSApp setMainMenu:bar];
    press(a, @"}", chord);
    expect([[a tabGroup] selectedWindow] == a, "a menu item with the same keys comes first");
    [NSApp setMainMenu:had];
    [a close];
    [b close];
    [c close];
}

static void checkSheetOnHiddenTab(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *sheet = makeWindow(@"Sheet", 0);
    [sheet setTabbingMode:NSWindowTabbingModeDisallowed];
    [NSApp activateIgnoringOtherApps:YES];
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    becomesKey(a);
    __block NSWindow *selected = nil;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillBeginSheetNotification
                                                                    object:b
                                                                     queue:nil
                                                                usingBlock:^(NSNotification *note) {
        selected = [[b tabGroup] selectedWindow];
    }];
    [b beginSheet:sheet completionHandler:^(NSModalResponse response) {}];
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    expect(selected == b, "a sheet on a hidden tab shows the tab before the notification");
    expect(becomesKey(sheet), "and takes the keys");
    [b endSheet:sheet];
    [a close];
    [b close];
}

static void spin(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES]) != nil)
        [NSApp sendEvent:event];
}

static BOOL onScreen(NSWindow *window)
{
    return [[NSWindow windowNumbersWithOptions:0] containsObject:@([window windowNumber])];
}

static BOOL waitFor(BOOL (^condition)(void))
{
    for (int i = 0; i < 40 && !condition(); i++)
        spin(0.1);
    return condition();
}

static NSWindow *makeChild(void)
{
    NSWindow *child = [[NSWindow alloc] initWithContentRect:NSMakeRect(250, 250, 60, 60)
                                                  styleMask:NSWindowStyleMaskBorderless
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    [child setReleasedWhenClosed:NO];
    return child;
}

static void checkAttachedWindows(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *child = makeChild(), *grandchild = makeChild();
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    NSWindowTabGroup *group = [a tabGroup];
    [group setSelectedWindow:a];
    [a addChildWindow:child ordered:NSWindowAbove];
    [child addChildWindow:grandchild ordered:NSWindowAbove];
    BOOL (^shown)(void) = ^{ return (BOOL)(onScreen(child) && onScreen(grandchild)); };
    BOOL (^hidden)(void) = ^{ return (BOOL)(!onScreen(child) && !onScreen(grandchild)); };
    expect(waitFor(shown), "the child windows of the shown tab are on the screen");
    [group setSelectedWindow:b];
    expect(waitFor(hidden), "they leave the screen with their tab");
    expect([child isVisible] && [child parentWindow] == a && [grandchild parentWindow] == child, "but stay visible and attached");
    [child orderFront:nil];
    spin(0.3);
    expect(hidden() && [group selectedWindow] == b, "ordering one front shows neither it nor its tab");
    [group setSelectedWindow:a];
    expect(waitFor(shown), "they come back with their tab");

    NSWindow *sheet = makeWindow(@"Sheet", 0);
    [sheet setTabbingMode:NSWindowTabbingModeDisallowed];
    [a beginSheet:sheet completionHandler:^(NSModalResponse response) {}];
    expect(waitFor(^{ return onScreen(sheet); }), "the sheet of the shown tab is on the screen");
    [group setSelectedWindow:b];
    expect(waitFor(^{ return (BOOL)!onScreen(sheet); }) && [a attachedSheet] == sheet, "it leaves with its tab and stays attached");
    [group setSelectedWindow:a];
    expect(waitFor(^{ return onScreen(sheet); }), "and comes back with it");

    // A window attached to the sheet goes with it.
    [child removeChildWindow:grandchild];
    [sheet addChildWindow:grandchild ordered:NSWindowAbove];
    expect(waitFor(shown), "a child window of the sheet is on the screen");
    [group setSelectedWindow:b];
    expect(waitFor(hidden), "it leaves with the sheet");
    [group setSelectedWindow:a];
    expect(waitFor(shown), "and comes back with it");
    [sheet removeChildWindow:grandchild];
    [child addChildWindow:grandchild ordered:NSWindowAbove];
    [a endSheet:sheet];

    [group setSelectedWindow:b];
    waitFor(hidden);
    [a moveTabToNewWindow:nil];
    expect(waitFor(shown), "the child windows come back when their hidden tab moves to a window of its own");
    [a addTabbedWindow:b ordered:NSWindowAbove];

    [b setIsVisible:NO];
    expect([[a tabGroup] windows].count == 1 && ![b isVisible], "setIsVisible:NO takes a tab out of its group");
    NSWindow *c = makeWindow(@"C", 0);
    [a addTabbedWindow:c ordered:NSWindowAbove];
    [[a tabGroup] setSelectedWindow:a];
    [c setIsVisible:YES];
    expect([[a tabGroup] selectedWindow] == c, "setIsVisible:YES shows a tab never shown");
    [a close];
    [b close];
    [c close];
}

static void checkReleasedParent(void)
{
    NSWindow *child = makeChild();
    @autoreleasepool {
        NSWindow *parent = makeWindow(@"Parent", 0);
        [parent orderFront:nil];
        [parent addChildWindow:child ordered:NSWindowAbove];
        if (onDarling()) {
            [child addChildWindow:parent ordered:NSWindowAbove];
            expect([parent parentWindow] == nil, "a parent does not become the child of its child");
        }
        [parent release];
    }
    for (int i = 0; i < 5; i++) {
        @autoreleasepool {
            spin(0.1);
        }
    }
    // macOS may keep the window. Darling must not reach the freed one.
    if (onDarling())
        expect([child parentWindow] == nil, "a child window forgets its freed parent");
    [child occlusionState];
    [child close];
}

// Without a window manager nothing is miniaturized, so the checks end there.
static void checkMiniaturize(void)
{
    NSWindow *alone = makeWindow(@"Alone", NSWindowStyleMaskMiniaturizable), *child = makeChild();
    NSWindow *a = makeWindow(@"A", NSWindowStyleMaskMiniaturizable), *b = makeWindow(@"B", NSWindowStyleMaskMiniaturizable);
    [alone setTabbingMode:NSWindowTabbingModeDisallowed];
    [alone makeKeyAndOrderFront:nil];
    [alone addChildWindow:child ordered:NSWindowAbove];
    settle();
    [alone miniaturize:nil];
    if (!waitFor(^{ return [alone isMiniaturized]; })) {
        if (onDarling())
            printf("SKIP nothing is miniaturized here\n");
        else
            expect(NO, "macOS miniaturizes the window");
        [alone close];
        return;
    }
    expect(waitFor(^{ return (BOOL)!onScreen(child); }) && [child parentWindow] == alone, "a child window leaves with its miniaturized window");
    [alone deminiaturize:nil];
    expect(waitFor(^{ return onScreen(child); }), "and comes back with it");
    if (onDarling()) {
        [alone miniaturize:nil];
        waitFor(^{ return (BOOL)!onScreen(child); });
        [NSApp hide:nil];
        spin(0.3);
        [NSApp unhide:nil];
        spin(0.5);
        expect([alone isMiniaturized] && !onScreen(child), "hiding and showing the application does not bring it back alone");
        __block int returned = 0;
        id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidDeminiaturizeNotification
                                                                        object:alone
                                                                         queue:nil
                                                                    usingBlock:^(NSNotification *note) { returned++; }];
        [alone orderOut:nil];
        waitFor(^{ return (BOOL)![alone isMiniaturized]; });
        spin(0.3);
        expect(![alone isMiniaturized] && !onScreen(child) && returned == 0, "nor does ordering the miniaturized window out");
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
    }
    [alone close];

    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    NSWindowTabGroup *group = [a tabGroup];
    [group setSelectedWindow:a];
    settle();
    __block int will = 0, did = 0, back = 0;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    NSMutableArray *observers = [NSMutableArray array];
    for (NSWindow *window in @[ a, b ]) {
        [observers addObject:[center addObserverForName:NSWindowWillMiniaturizeNotification object:window queue:nil usingBlock:^(NSNotification *note) { will++; }]];
        [observers addObject:[center addObserverForName:NSWindowDidMiniaturizeNotification object:window queue:nil usingBlock:^(NSNotification *note) { did++; }]];
        [observers addObject:[center addObserverForName:NSWindowDidDeminiaturizeNotification object:window queue:nil usingBlock:^(NSNotification *note) { back++; }]];
    }
    [b miniaturize:nil];
    spin(1);
    expect(![a isMiniaturized] && ![b isMiniaturized] && will == 0, "miniaturize: does nothing in a hidden tab");
    [a miniaturize:nil];
    expect(waitFor(^{ return (BOOL)([a isMiniaturized] && [b isMiniaturized]); }), "the shown tab miniaturizes the group");
    waitFor(^{ return (BOOL)(did == 2); });
    expect(will == 2 && did == 2, "with the notifications of every tab");
    [b deminiaturize:nil];
    expect(waitFor(^{ return (BOOL)(![a isMiniaturized] && ![b isMiniaturized] && onScreen(a)); }) && [group selectedWindow] == a,
           "a hidden tab brings the group back and is not selected");
    waitFor(^{ return (BOOL)(back == 2); });
    expect(back == 2, "every tab hears that too");
    [a miniaturize:nil];
    waitFor(^{ return [a isMiniaturized]; });
    [b makeKeyAndOrderFront:nil];
    expect(waitFor(^{ return (BOOL)(onScreen(b) && ![a isMiniaturized] && ![b isMiniaturized]); }) && [group selectedWindow] == b && !onScreen(a),
           "ordering a hidden tab front shows it in place of the miniaturized one");
    [group setSelectedWindow:a];
    expect(waitFor(^{ return onScreen(a); }) && ![a isMiniaturized], "which is not miniaturized any more");
    for (id observer in observers)
        [center removeObserver:observer];
    [a close];
    [b close];
}

static void checkClose(void)
{
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0), *c = makeWindow(@"C", 0);
    Asked *asked = [[[Asked alloc] init] autorelease];
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    [a addTabbedWindow:c ordered:NSWindowAbove];
    NSArray *tabs = [[a tabGroup] windows];
    NSWindow *first = [tabs objectAtIndex:0], *second = [tabs objectAtIndex:1];
    for (NSWindow *window in tabs)
        [window setDelegate:asked];
    [[a tabGroup] setSelectedWindow:first];

    settle();
    NSBitmapImageRep *blank = render(barOf(first));
    [second setTitle:[@"" stringByPaddingToLength:200 withString:@"long title " startingAtIndex:0]];
    settle();
    expect(sameButton(first, blank, 1, 3), "a long title leaves the close button's area free");
    // Sent events do not show the button on macOS, so the rest is checked here only.
    if (!onDarling())
        return;
    click(first, closeMiddle(first, 1, 3), closeMiddle(first, 1, 3));
    expect([[a tabGroup] selectedWindow] == second && asked->count == 0, "a button that does not show closes nothing");
    [[a tabGroup] setSelectedWindow:first];
    blank = render(barOf(first));
    [barOf(first) setNeedsDisplay:NO];
    [first sendEvent:mouseEvent(first, NSEventTypeMouseMoved, closeMiddle(first, 1, 3))];
    expect([barOf(first) needsDisplay] && !sameButton(first, blank, 1, 3) && sameButton(first, blank, 0, 3),
           "the tab under the pointer, and only it, shows a close button");
    cross(first, NSEventTypeMouseExited, closeMiddle(first, 1, 3));
    expect(sameButton(first, blank, 1, 3), "which goes as the pointer leaves");
    cross(first, NSEventTypeMouseEntered, closeMiddle(first, 1, 3));
    expect(!sameButton(first, blank, 1, 3), "and shows as it enters");

    click(first, closeMiddle(first, 1, 3), tabMiddle(first, 1));
    expect([[a tabGroup] selectedWindow] == first && asked->count == 0, "a press that leaves the button does nothing");
    asked->refuses = YES;
    click(first, closeMiddle(first, 1, 3), closeMiddle(first, 1, 3));
    expect(asked->count == 1 && [[[a tabGroup] windows] count] == 3, "windowShouldClose: can keep the tab");
    asked->refuses = NO;
    // Without a window manager nothing gets the keyboard back from the sheets above, and the application is inactive.
    [NSApp activateIgnoringOtherApps:YES];
    [first makeKeyAndOrderFront:nil];
    expect(becomesKey(first), "the shown tab has the keys");
    NSWindow *sheet = makeWindow(@"Sheet", 0);
    [sheet setTabbingMode:NSWindowTabbingModeDisallowed];
    asked->sheet = sheet;
    [first setFrameOrigin:NSMakePoint(NSMinX([first frame]) + 120, NSMinY([first frame]))];
    [first sendEvent:mouseEvent(first, NSEventTypeMouseMoved, closeMiddle(first, 1, 3))];
    click(first, closeMiddle(first, 1, 3), closeMiddle(first, 1, 3));
    expect([[a tabGroup] selectedWindow] == second, "a tab that asks in a sheet is shown");
    expect(fabs(NSMidX([sheet frame]) - NSMidX([second frame])) <= 1, "with the sheet on it, though the window moved");
    expect(becomesKey(sheet), "and the sheet takes the keys");
    [second endSheet:sheet];
    asked->sheet = nil;
    [[a tabGroup] setSelectedWindow:first];
    [first sendEvent:mouseEvent(first, NSEventTypeMouseMoved, closeMiddle(first, 1, 3))];
    click(first, closeMiddle(first, 1, 3), closeMiddle(first, 1, 3));
    expect(asked->count == 3 && [[[a tabGroup] windows] count] == 2 && [[a tabGroup] selectedWindow] == first,
           "the button closes its tab's window and keeps the selection");
    // The pointer has not moved and is now in the first of two tabs.
    NSBitmapImageRep *followed = render(barOf(first));
    cross(first, NSEventTypeMouseExited, closeMiddle(first, 0, 2));
    expect(!sameButton(first, followed, 0, 2), "the button follows to the tab now under the pointer");

    blank = render(barOf(first));
    [first sendEvent:mouseEvent(first, NSEventTypeMouseMoved, closeMiddle(first, 0, 2))];
    [first setContentSize:NSMakeSize(600, 300)];
    expect(sameButton(first, blank, 0, 2), "a bar that moves from under the pointer shows no button");
    [first setContentSize:NSMakeSize(600, 172)];
    [first sendEvent:mouseEvent(first, NSEventTypeMouseMoved, closeMiddle(first, 0, 2))];
    NSWindow *other = [[[a tabGroup] windows] objectAtIndex:1];
    [[a tabGroup] setSelectedWindow:other];
    [[a tabGroup] setSelectedWindow:first];
    expect(sameButton(first, blank, 0, 2), "a tab that was hidden has forgotten the pointer");

    NSView *old = [[barOf(first) retain] autorelease];
    int watching = 0;
    for (NSTrackingArea *area in [old trackingAreas])
        watching += ([area options] & NSTrackingMouseMoved) != 0;
    expect(watching == 1, "the bar watches the pointer");
    [first sendEvent:mouseEvent(first, NSEventTypeMouseMoved, closeMiddle(first, 0, 2))];
    click(first, closeMiddle(first, 0, 2), closeMiddle(first, 0, 2));
    expect(![first isVisible] && [other isVisible] && barOf(other) == nil && [[old trackingAreas] count] == 0,
           "closing the bar's own window shows the other tab, without a bar");

    [other toggleTabBar:nil];
    blank = render(barOf(other));
    [other sendEvent:mouseEvent(other, NSEventTypeMouseMoved, closeMiddle(other, 0, 1))];
    [other orderOut:nil];
    [other makeKeyAndOrderFront:nil];
    expect(sameButton(other, blank, 0, 1), "a window ordered out has forgotten the pointer");

    NSWindow *d = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200)
                                              styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];
    [d toggleTabBar:nil];
    [d makeKeyAndOrderFront:nil];
    blank = render(barOf(d));
    [d sendEvent:mouseEvent(d, NSEventTypeMouseMoved, closeMiddle(d, 0, 1))];
    expect(sameButton(d, blank, 0, 1), "a window without a close button has none on its tab");

    // Twelve tabs in 300 points are 25 wide each.
    NSWindow *e = makeWindow(@"E", 0);
    [e setContentSize:NSMakeSize(300, 200)];
    [e makeKeyAndOrderFront:nil];
    for (int i = 0; i < 11; i++)
        [e addTabbedWindow:makeWindow(@"N", 0) ordered:NSWindowAbove];
    blank = render(barOf(e));
    [e sendEvent:mouseEvent(e, NSEventTypeMouseMoved, closeMiddle(e, 0, 12))];
    BOOL unshown = sameButton(e, blank, 0, 12);
    click(e, closeMiddle(e, 0, 12), closeMiddle(e, 0, 12));
    expect(unshown && [[[e tabGroup] windows] count] == 12, "a tab too narrow for the button has none");
}

@interface Maker : NSObject <NSWindowDelegate, NSApplicationDelegate> {
@public
    int count;
    id sender;
}
@end
@implementation Maker
- (void)newWindowForTab:(id)from
{
    count++;
    sender = from;
}
@end

// The plus button is 28 wide, at the end of the bar, which is as wide as the window. On macOS it is no part of
// the element that holds the tabs.
static NSPoint plusMiddle(NSWindow *window)
{
    return NSMakePoint(NSWidth([window frame]) - 14, NSMidY(barFrame(window)));
}

static void checkPlus(void)
{
    Maker *maker = [[[Maker alloc] init] autorelease];
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0);
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    NSWindow *first = [[[a tabGroup] windows] objectAtIndex:0], *last = [[[a tabGroup] windows] objectAtIndex:1];
    [[a tabGroup] setSelectedWindow:first];
    settle();
    [first display];
    click(first, plusMiddle(first), plusMiddle(first));
    expect([[a tabGroup] selectedWindow] == last, "without newWindowForTab: the last tab reaches the end of the bar");

    [first close];
    [last close];
    // The delegate comes first: macOS did not look again for one set later.
    a = makeWindow(@"A", 0), b = makeWindow(@"B", 0);
    [a setDelegate:maker];
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    first = a, last = b;
    [[a tabGroup] setSelectedWindow:first];
    settle();
    [first display];
    click(first, plusMiddle(first), plusMiddle(first));
    expect(maker->count == 1 && maker->sender == first && [[a tabGroup] selectedWindow] == first,
           "the plus button sends newWindowForTab: to the window's delegate, from the window");
    if (onDarling()) {
        // Darling's choice, not measured on macOS.
        click(first, plusMiddle(first), tabMiddle(first, 0));
        expect(maker->count == 1 && [[a tabGroup] selectedWindow] == first, "a press that leaves it does nothing");
        // 28 and a bit from the end: still the last tab.
        NSPoint edge = plusMiddle(first);
        edge.x -= 16;
        click(first, edge, edge);
        expect(maker->count == 1 && [[a tabGroup] selectedWindow] == last, "the tabs end where the button starts");
    }
    // Each bar asks from its own window, whichever window is key.
    [[a tabGroup] setSelectedWindow:first];
    NSWindow *other = makeWindow(@"Other", 0);
    [other makeKeyAndOrderFront:nil];
    [other toggleTabBar:nil];
    settle();
    [first display];
    [other display];
    int before = maker->count;
    click(other, plusMiddle(other), plusMiddle(other));
    expect(maker->count == before, "another window's delegate makes no tabs for a window");
    click(first, plusMiddle(first), plusMiddle(first));
    expect(maker->count == before + 1 && maker->sender == first, "and makes its own while another window is key");
    if (onDarling()) {
        // macOS did not show the button for a delegate set this late.
        [other setDelegate:maker];
        [barOf(other) setNeedsDisplay:YES];
        [other displayIfNeeded];
        click(other, plusMiddle(other), plusMiddle(other));
        expect(maker->count == before + 2 && maker->sender == other, "a later delegate is seen as the bar draws");
        [other setDelegate:nil];
    }
    before = maker->count;
    [other close];
    [first setDelegate:nil];
    [first close];
    [last close];

    [NSApp setDelegate:maker];
    NSWindow *c = makeWindow(@"C", 0);
    [c makeKeyAndOrderFront:nil];
    [c toggleTabBar:nil];
    settle();
    [c display];
    click(c, plusMiddle(c), plusMiddle(c));
    expect(maker->count == before + 1 && maker->sender == c, "the application's delegate can make tabs, also for a lone window");
    [NSApp setDelegate:nil];
    [c close];
}

// Everything is mirrored: the first tab is the rightmost.
static void checkRightToLeft(void)
{
    Maker *maker = [[[Maker alloc] init] autorelease];
    NSWindow *a = makeWindow(@"A", 0), *b = makeWindow(@"B", 0);
    [a makeKeyAndOrderFront:nil];
    [a addTabbedWindow:b ordered:NSWindowAbove];
    settle();
    NSRect frame = barFrame(a);
    NSPoint right = NSMakePoint(NSMaxX(frame) - 150, NSMidY(frame)), left = NSMakePoint(NSMinX(frame) + 150, NSMidY(frame));
    [[a tabGroup] setSelectedWindow:b];
    settle();
    click(b, right, right);
    expect([[a tabGroup] selectedWindow] == a, "right to left: the first tab is on the right");
    click(a, left, left);
    expect([[a tabGroup] selectedWindow] == b, "and the second on its left");
    NSView *view = makeAccessory([NSView class], 30);
    [[a tab] setAccessoryView:view];
    settle();
    [b layoutIfNeeded];
    // This helper wants the point 4 after the trailing end of the view.
    expect(accessoryIn(view, b, 300 + 4 + 30 + 4), "accessory views are at the left end of their tab");
    if (onDarling()) {
        BOOL mirrored = NO;
        for (NSTrackingArea *area in [barOf(b) trackingAreas])
            mirrored |= [[area owner] isEqual:@"A"] && NSMinX([area rect]) == 300;
        expect(mirrored, "so are the tool tips");
        [a setDelegate:maker];
        [b setDelegate:maker];
        [barOf(b) setNeedsDisplay:YES];
        [b displayIfNeeded];
        NSPoint plus = NSMakePoint(NSMinX(frame) + 14, NSMidY(frame));
        click(b, plus, plus);
        expect(maker->count == 1, "the plus button is at the left end of the bar");
        // 572 points are left for the tabs, and the second ends at 28 + 286.
        NSPoint button = NSMakePoint(NSMinX(frame) + 314 - 13, NSMidY(frame));
        [b sendEvent:mouseEvent(b, NSEventTypeMouseMoved, button)];
        click(b, button, button);
        expect(![b isVisible] && [a isVisible], "a close button is at the right end of its tab");
    }
}

// macOS takes the direction from the arguments of a second process, Darling's application is asked for it.
static BOOL rightToLeft;
@interface DirectedApplication : NSApplication
@end
@implementation DirectedApplication
- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection
{
    return rightToLeft ? NSUserInterfaceLayoutDirectionRightToLeft : NSUserInterfaceLayoutDirectionLeftToRight;
}
@end

static void start(void)
{
    onDarling() ? [DirectedApplication sharedApplication] : [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    [NSApp activateIgnoringOtherApps:YES];
}

int main(int argc, char **argv)
{
    // A test that hangs still says where.
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        if (argc > 1) {
            // The first process waits for this one.
            alarm(60);
            start();
            checkRightToLeft();
            return failures ? 1 : 0;
        }
        if (!onDarling()) {
            NSArray *arguments = [NSArray arrayWithObjects:@"-AppleTextDirection", @"YES",
                                                           @"-NSForceRightToLeftWritingDirection", @"YES", nil];
            NSTask *task = [NSTask launchedTaskWithLaunchPath:[[NSBundle mainBundle] executablePath] arguments:arguments];
            [task waitUntilExit];
            expect([task terminationStatus] == 0, "the checks from right to left");
        }
        start();
        checkGeometry();
        checkSizes();
        checkClicks();
        checkFullSize();
        checkToolbar();
        checkDrawing();
        checkOwnLook();
        checkAccessory();
        checkRemovalDuringLayout();
        checkToggle();
        checkSwitching();
        checkSheetOnHiddenTab();
        checkAttachedWindows();
        checkReleasedParent();
        checkMiniaturize();
        checkClose();
        checkPlus();
        if (onDarling()) {
            rightToLeft = YES;
            checkRightToLeft();
        }
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
