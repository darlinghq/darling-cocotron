// Copyright (C) 2026 Lubos Dolezel
// An external driver on the test's own display moves the pointer to each TARGET.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@interface TooltipOwner : NSObject <NSViewToolTipOwner> {
    NSString *_text;
    NSUInteger _calls;
    BOOL _removeOnQuery;
}
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSUInteger calls;
@property (nonatomic) BOOL removeOnQuery;
@end

@implementation TooltipOwner
@synthesize text = _text, calls = _calls, removeOnQuery = _removeOnQuery;
- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag
              point:(NSPoint)point userData:(void *)data {
    self.calls++;
    if (self.removeOnQuery)
        [view removeToolTip:tag];
    return self.text;
}
@end

@interface TrackingOwner : NSObject {
    NSUInteger _entered;
    NSUInteger _exited;
}
@property (nonatomic) NSUInteger entered;
@property (nonatomic) NSUInteger exited;
@end

@implementation TrackingOwner
@synthesize entered = _entered, exited = _exited;
- (void)mouseEntered:(NSEvent *)event { self.entered++; }
- (void)mouseExited:(NSEvent *)event { self.exited++; }
@end

static void requireCondition(BOOL condition, const char *description) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", description);
        exit(1);
    }
}

static void iterate(void) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
}

static BOOL containsText(NSView *view, NSString *text) {
    if ([view isKindOfClass:[NSTextField class]] &&
        [[(NSTextField *)view stringValue] isEqualToString:text])
        return YES;
    for (NSView *child in view.subviews)
        if (containsText(child, text))
            return YES;
    return NO;
}

static BOOL visibleTip(NSString *text, NSWindow *target) {
    for (NSWindow *window in NSApp.windows) {
        if (window != target && window.isVisible && window.ignoresMouseEvents &&
            containsText(window.contentView, text))
            return YES;
    }
    return NO;
}

static void expectTip(NSString *text, NSWindow *target, const char *message) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:7];
    while (!visibleTip(text, target) && deadline.timeIntervalSinceNow > 0)
        iterate();
    requireCondition(visibleTip(text, target), message);
}

static void expectNoTip(NSString *text, NSWindow *target, NSTimeInterval duration, const char *message) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:duration];
    while (deadline.timeIntervalSinceNow > 0) {
        requireCondition(!visibleTip(text, target), message);
        iterate();
    }
}

static void move(NSView *view, NSPoint point, const char *label) {
    NSPoint location = [view convertPoint:point toView:nil];
    NSRect screen = [view.window convertRectToScreen:NSMakeRect(location.x, location.y, 1, 1)];
    printf("TARGET %s %.0f %.0f\n", label, screen.origin.x, screen.origin.y);
    fflush(stdout);
}

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app finishLaunching];
        [app activateIgnoringOtherApps:YES];
        // An in-process registration default keeps pending and visible phases distinct.
        [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"NSInitialToolTipDelay": @1200}];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(120, 110, 340, 230)
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Owned tooltip registration regression";
        window.acceptsMouseMovedEvents = YES;
        NSView *view = [[NSView alloc] initWithFrame:window.contentView.bounds];
        window.contentView = view;
        [window makeKeyAndOrderFront:nil];

        TooltipOwner *outer = [TooltipOwner new];
        outer.text = @"Owned outer tool tip";
        TooltipOwner *inner = [TooltipOwner new];
        inner.text = @"Owned inner tool tip";
        const NSRect innerRect = NSMakeRect(140, 80, 65, 65);
        [view addToolTipRect:NSMakeRect(70, 50, 215, 145) owner:outer userData:NULL];
        NSToolTipTag innerTag = [view addToolTipRect:innerRect owner:inner userData:NULL];
        TrackingOwner *tracking = [TrackingOwner new];
        NSTrackingArea *trackingArea = [[NSTrackingArea alloc]
            initWithRect:innerRect
                 options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways
                   owner:tracking userInfo:nil];
        [view addTrackingArea:trackingArea];

        move(view, NSMakePoint(90, 110), "outer");
        expectTip(outer.text, window, "initial outer tooltip");
        NSToolTipTag unrelated = [view addToolTipRect:NSMakeRect(10, 10, 25, 25)
                                                owner:@"Outside registration" userData:NULL];
        [view removeToolTip:unrelated];
        requireCondition(visibleTip(outer.text, window), "removing an unrelated tag leaves the active tip visible");
        move(view, NSMakePoint(160, 110), "inner");
        expectTip(inner.text, window, "inner tooltip replaces outer");
        move(view, NSMakePoint(90, 110), "outer-again");
        expectTip(outer.text, window, "outer tooltip restored when inner is exited");
        requireCondition(tracking.entered >= 1 && tracking.exited >= 1,
              "ordinary tracking receives enter and exit");

        NSUInteger earlierCalls = inner.calls;
        move(view, NSMakePoint(160, 110), "inner-pending");
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (inner.calls == earlierCalls && deadline.timeIntervalSinceNow > 0)
            iterate();
        requireCondition(inner.calls > earlierCalls && !visibleTip(inner.text, window), "inner has a pending tooltip");
        [view removeToolTip:innerTag];
        expectNoTip(inner.text, window, 2.4, "removed pending registration must not appear");

        inner.text = @"Owned replacement inner tool tip";
        innerTag = [view addToolTipRect:innerRect owner:inner userData:NULL];
        move(view, NSMakePoint(280, 110), "outer-before-visible-removal");
        expectTip(outer.text, window, "outer tooltip after pending removal");
        move(view, NSMakePoint(160, 110), "inner-visible");
        expectTip(inner.text, window, "replacement tooltip shown");
        [view removeToolTip:innerTag];
        expectNoTip(inner.text, window, 0.25, "visible removed tooltip disappears without pointer motion");

        move(view, NSMakePoint(90, 110), "outer-before-remove-all");
        expectTip(outer.text, window, "remaining outer registration still works");

        inner.text = @"Owned removed during callback tooltip";
        inner.removeOnQuery = YES;
        earlierCalls = inner.calls;
        [view addToolTipRect:innerRect owner:inner userData:NULL];
        move(view, NSMakePoint(160, 110), "inner-removes-itself");
        deadline = [NSDate dateWithTimeIntervalSinceNow:5];
        while (inner.calls == earlierCalls && deadline.timeIntervalSinceNow > 0)
            iterate();
        requireCondition(inner.calls > earlierCalls, "the owner removed its registration during lookup");
        expectNoTip(inner.text, window, 2.4, "a removed callback result must not be presented");
        expectTip(outer.text, window, "a declined stale selection leaves the outer tooltip visible");
        [view removeAllToolTips];
        expectNoTip(outer.text, window, 0.25, "removing all tooltip registrations dismisses the active one");
        requireCondition([[view trackingAreas] containsObject:trackingArea], "ordinary tracking registration remains");
        [window close];
        puts("PASS nested tooltip re-entry, pending and visible removal, and ordinary tracking");
    }
    return 0;
}
