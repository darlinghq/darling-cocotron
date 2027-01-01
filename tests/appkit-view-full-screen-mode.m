// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Darling contributors
//
// -[NSView enterFullScreenMode:withOptions:], isInFullScreenMode and exitFullScreenModeWithOptions:. Needs a window
// server. Sizes are compared with the window the view got, as a compositor may give it another size than asked.
// Not covered: that the window covers the screen and gets real key events.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void run(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.0]];
}

static BOOL fills(NSView *view) {
    return NSEqualSizes([view frame].size, [[[view window] contentView] bounds].size);
}

@interface KeyView : NSView {
@public
    NSWindow *leaveOutside;
}
@end

@implementation KeyView
- (BOOL) acceptsFirstResponder {
    return YES;
}
- (void) viewDidMoveToWindow {
    if (leaveOutside != nil && [self window] != nil && [self window] != leaveOutside)
        [self exitFullScreenModeWithOptions: nil];
}
@end

static NSView *newView(Class viewClass) {
    return [[[viewClass alloc] initWithFrame: NSMakeRect(20, 30, 200, 100)] autorelease];
}

// The frames of the view and of its siblings, in order.
static NSArray *framesIn(NSView *parent) {
    NSMutableArray *frames = [NSMutableArray array];
    for (NSView *subview in [parent subviews])
        [frames addObject: NSStringFromRect([subview frame])];
    return frames;
}

@interface RaisingView : NSView {
@public
    NSWindow *raiseOutside;
}
@end

@implementation RaisingView
- (void) viewDidMoveToWindow {
    if (raiseOutside != nil && [self window] != nil && [self window] != raiseOutside)
        [NSException raise: NSGenericException format: @"test"];
}
@end

static void expectRoundTrip(NSView *view, const char *what) {
    NSView *parent = [view superview];
    NSArray *frames = framesIn(parent);
    BOOL ok = [view enterFullScreenMode: nil withOptions: nil];
    run();
    ok = ok && [view isInFullScreenMode] && fills(view);
    [view exitFullScreenModeWithOptions: nil];
    run();
    expect(ok && [view superview] == parent && [framesIn(parent) isEqual: frames], what);
}

static void testContainers(NSView *content) {
    NSBox *box = [[[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *boxed = newView([NSView class]);
    [content addSubview: box];
    [box setContentView: boxed];
    expectRoundTrip(boxed, "a box's content view goes and comes back");
    expect([box contentView] == boxed, "the box has its content view again");
    [box removeFromSuperview];

    NSView *first = newView([NSView class]), *middle = newView([NSView class]), *last = newView([NSView class]);
    NSStackView *stack = [NSStackView stackViewWithViews: [NSArray arrayWithObjects: first, middle, last, nil]];
    [content addSubview: stack];
    [stack setCustomSpacing: 20 afterView: middle];
    run();
    expectRoundTrip(middle, "an arranged view of a stack view goes and comes back, siblings unmoved");
    expect([[stack arrangedSubviews] indexOfObjectIdenticalTo: middle] == 1 && [stack customSpacingAfterView: middle] == 20,
           "same arranged position and spacing");
    [middle enterFullScreenMode: nil withOptions: nil];
    [stack setCustomSpacing: 30 afterView: middle];
    [stack setVisibilityPriority: NSStackViewVisibilityPriorityDetachOnlyIfNecessary forView: middle];
    [middle exitFullScreenModeWithOptions: nil];
    expect([stack customSpacingAfterView: middle] == 30, "stack view calls name the view in full screen");
    [middle enterFullScreenMode: nil withOptions: nil];
    [stack removeView: middle];
    [middle exitFullScreenModeWithOptions: nil];
    expect([[stack subviews] count] == 2 && [middle superview] == nil, "a view removed from the stack view stays out");
    [stack removeFromSuperview];

    NSSplitView *split = [[[NSSplitView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *left = newView([NSView class]), *right = newView([NSView class]);
    [content addSubview: split];
    [split setArrangesAllSubviews: NO];
    [split addArrangedSubview: left];
    [split addArrangedSubview: right];
    [split setHoldingPriority: 300 forSubviewAtIndex: 0];
    expectRoundTrip(left, "a pane of a split view goes and comes back, the other unmoved");
    expect([split holdingPriorityForSubviewAtIndex: 0] == 300, "same holding priority");
    expect([[split arrangedSubviews] indexOfObjectIdenticalTo: left] == 0, "still the first arranged subview");
    [split removeFromSuperview];

    NSViewController *pane = [[[NSViewController alloc] init] autorelease];
    NSViewController *rest = [[[NSViewController alloc] init] autorelease];
    [pane setView: newView([NSView class])];
    [rest setView: newView([NSView class])];
    NSSplitViewController *controller = [[[NSSplitViewController alloc] init] autorelease];
    [controller addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: pane]];
    [controller addSplitViewItem: [NSSplitViewItem splitViewItemWithViewController: rest]];
    [[controller view] setFrame: NSMakeRect(0, 0, 300, 200)];
    [content addSubview: [controller view]];
    run();
    expectRoundTrip([pane view], "a pane of a split view controller goes and comes back");
    [[controller view] removeFromSuperview];

    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *document = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1000, 1000)] autorelease];
    [content addSubview: scroll];
    [scroll setDocumentView: document];
    [[scroll contentView] scrollToPoint: NSMakePoint(100, 200)];
    NSPoint origin = [[scroll contentView] bounds].origin;
    expectRoundTrip(document, "a document view goes and comes back");
    expect([scroll documentView] == document && NSEqualPoints([[scroll contentView] bounds].origin, origin),
           "document view and scroll position kept");
    [scroll removeFromSuperview];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSView *content = [window contentView];
    NSView *below = newView([NSView class]);
    KeyView *view = (KeyView *) newView([KeyView class]);
    NSView *above = newView([NSView class]);
    [view setAutoresizingMask: NSViewMaxXMargin];
    [content addSubview: below];
    [content addSubview: view];
    [content addSubview: above];
    [above setTranslatesAutoresizingMaskIntoConstraints: NO];
    NSLayoutConstraint *constraint = [[above leftAnchor] constraintEqualToAnchor: [view leftAnchor]];
    [constraint setActive: YES];
    [window makeKeyAndOrderFront: nil];
    [window makeFirstResponder: view];
    [window setAcceptsMouseMovedEvents: YES];
    run();

    [view exitFullScreenModeWithOptions: nil];
    expect([view superview] == content && ![view isInFullScreenMode], "exit without enter does nothing");
    NSDictionary *level = [NSDictionary dictionaryWithObject: [NSNumber numberWithInteger: NSFloatingWindowLevel]
                                                      forKey: NSFullScreenModeWindowLevel];
    expect([view enterFullScreenMode: [window screen] withOptions: level], "enter answers YES");
    run();
    expect([view isInFullScreenMode], "is in full screen mode");
    expect([view window] != nil && [view window] != window, "the view is in a window of its own");
    expect(fills(view), "the view fills that window");
    expect([[view window] level] == NSFloatingWindowLevel, "the window has the asked level");
    expect([[view window] acceptsMouseMovedEvents], "mouse moved events as in the old window");
    expect([[view window] firstResponder] == view, "the view is first responder");
    expect(![view enterFullScreenMode: [window screen] withOptions: nil], "a second enter answers NO");

    [view exitFullScreenModeWithOptions: nil];
    expect(![view isInFullScreenMode], "not in full screen mode after exit");
    expect([[content subviews] count] == 3 && [[content subviews] objectAtIndex: 1] == view, "same place among siblings");
    expect(NSEqualRects([view frame], NSMakeRect(20, 30, 200, 100)), "same frame");
    expect([view autoresizingMask] == NSViewMaxXMargin, "same autoresizing mask");
    expect([constraint isActive], "the superview's constraint is active again");
    expect([window firstResponder] == view, "first responder again");

    // The old window's first responder was another view: exit does not hand it to the view.
    [window makeFirstResponder: window];
    [view enterFullScreenMode: nil withOptions: nil];
    [[view window] close];
    run();
    expect(![view isInFullScreenMode] && [view superview] == content, "closing the full screen window exits");
    expect([window firstResponder] == window, "the view did not become first responder");

    view->leaveOutside = window;
    [view enterFullScreenMode: nil withOptions: nil];
    run();
    expect(![view isInFullScreenMode] && [view superview] == content && [view window] == window &&
           [[content subviews] count] == 3, "exit from viewDidMoveToWindow leaves the view at home");
    view->leaveOutside = nil;

    NSView *elsewhere = newView([NSView class]);
    [view enterFullScreenMode: nil withOptions: nil];
    [elsewhere addSubview: view];
    run();
    expect([view superview] == elsewhere && [view autoresizingMask] == NSViewMaxXMargin &&
           [[content subviews] count] == 2, "a view moved by the application keeps its mask, no placeholder stays");
    [content addSubview: view];

    // Two views with presentation options, leaving in the order they came; one is the window's content view.
    NSApplicationPresentationOptions before = [NSApp presentationOptions];
    NSDictionary *hide = [NSDictionary
            dictionaryWithObject: [NSNumber numberWithUnsignedInteger: NSApplicationPresentationHideDock]
                          forKey: NSFullScreenModeApplicationPresentationOptions];
    NSWindow *other = [[NSWindow alloc] initWithContentRect: NSMakeRect(600, 100, 200, 100)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
    NSView *whole = [other contentView];
    [whole enterFullScreenMode: nil withOptions: hide];
    [view enterFullScreenMode: nil withOptions: hide];
    expect([whole isInFullScreenMode] && [other contentView] != whole, "a content view enters");
    expect([NSApp presentationOptions] == NSApplicationPresentationHideDock, "presentation options set");
    [whole exitFullScreenModeWithOptions: nil];
    [view exitFullScreenModeWithOptions: nil];
    expect([other contentView] == whole && [whole window] == other, "content view back");
    expect([NSApp presentationOptions] == before, "presentation options as before the first");

    testContainers(content);

    RaisingView *raising = (RaisingView *) newView([RaisingView class]);
    [content addSubview: raising];
    raising->raiseOutside = window;
    BOOL raised = NO;
    @try {
        [raising enterFullScreenMode: nil withOptions: hide];
    } @catch (NSException *exception) {
        raised = YES;
    }
    expect(raised && ![raising isInFullScreenMode] && [raising superview] == content &&
           NSEqualRects([raising frame], NSMakeRect(20, 30, 200, 100)), "a view that raises is put back");
    expect([NSApp presentationOptions] == before, "and the presentation options are as before");
    raising->raiseOutside = nil;
    expect([raising enterFullScreenMode: nil withOptions: nil], "a second enter works");
    [raising exitFullScreenModeWithOptions: nil];
    expect([raising superview] == content, "and exit works");

    [view enterFullScreenMode: nil withOptions: nil];
    NSWindow *full = [view window];
    [view removeFromSuperview];
    expect(![view isInFullScreenMode], "a view that was removed is not in full screen mode");
    run();
    expect(![full isVisible], "its full screen window is gone");

    printf("%d failure(s)\n", failures);
    [other close];
    [window close];
    [pool drain];
    return failures != 0;
}
