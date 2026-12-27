// Copyright (C) 2026 Lubos Dolezel
//
// -[NSViewController transitionFromViewController:toViewController:options:completionHandler:] puts the
// view of one child in the place of another's. Passes on macOS 26.7.3.
// darling issue 5216: the game Snk quit because the method was missing.
// CFLAGS: -fno-objc-arc -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

static NSMutableString *events;

@interface Child : NSViewController {
    NSString *_tag;
}
@property (copy) NSString *tag;
@end

@implementation Child
@synthesize tag = _tag;
- (void) loadView {
    self.view = [[[NSView alloc] initWithFrame: NSMakeRect(5, 6, 50, 40)] autorelease];
}
- (void) viewWillAppear { [events appendFormat: @"%@+ ", _tag]; }
- (void) viewDidAppear { [events appendFormat: @"%@++ ", _tag]; }
- (void) viewWillDisappear { [events appendFormat: @"%@- ", _tag]; }
- (void) viewDidDisappear { [events appendFormat: @"%@-- ", _tag]; }
@end

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL) isFlipped { return YES; }
@end

static const NSRect start = {{10, 20}, {100, 60}};
static NSViewController *parent;
static Child *a, *b;
static NSView *other;
static NSWindow *window;
static int completions;

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// Waits for the handlers, for as long as a slow machine may need.
static void waitForCompletions(int count) {
    for (int i = 0; i < 100 && completions < count; i++)
        spin(0.05);
    CHECK(completions == count);
}

static Child *child(NSString *tag) {
    Child *controller = [[[Child alloc] init] autorelease];
    controller.tag = tag;
    return controller;
}

// A window with a's view below another view; b's view is not in it.
static void setUp(Class viewClass) {
    [window close];
    parent = [[NSViewController alloc] init];
    parent.view = [[[viewClass alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    parent.view.wantsLayer = YES;
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                         styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    window.releasedWhenClosed = NO;
    window.contentView = parent.view;
    [window orderFront: nil];
    a = child(@"a");
    b = child(@"b");
    [parent addChildViewController: a];
    [parent addChildViewController: b];
    a.view.frame = start;
    other = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
    [parent.view addSubview: a.view];
    [parent.view addSubview: other];
    spin(0.3);
    events = [NSMutableString string];
    completions = 0;
}

static void transition(NSViewController *from, NSViewController *to, NSViewControllerTransitionOptions options) {
    [parent transitionFromViewController: from toViewController: to options: options completionHandler: ^{
        CHECK([NSThread isMainThread]);
        completions++;
    }];
}

static void checkOnlyInPlaceAt(int line, Child *shown, Child *gone) {
    int before = failures;
    NSArray *expected = @[shown.view, other];
    CHECK([parent.view.subviews isEqualToArray: expected]);
    CHECK(gone.view.superview == nil);
    CHECK(NSEqualRects(shown.view.frame, start) && shown.view.alphaValue == 1 && !shown.view.hidden);
    if (failures != before)
        printf("  called from line %d: frame %s alpha %g hidden %d\n", line, [NSStringFromRect(shown.view.frame) UTF8String],
               shown.view.alphaValue, shown.view.hidden);
}
#define checkOnlyInPlace(shown, gone) checkOnlyInPlaceAt(__LINE__, shown, gone)

static void testNoEffect(void) {
    setUp([NSView class]);
    b.view.alphaValue = 0.25;
    transition(a, b, NSViewControllerTransitionAllowUserInteraction);
    // Everything has happened when the method returns.
    CHECK(completions == 1);
    checkOnlyInPlace(b, a);
    CHECK([events isEqualToString: @"b+ a- b++ a-- "]);
    CHECK(NSEqualRects(a.view.frame, start) && a.view.alphaValue == 1);
    CHECK([parent.childViewControllers count] == 2);

    setUp([NSView class]);
    b.view.hidden = YES;
    transition(a, b, NSViewControllerTransitionNone);
    checkOnlyInPlace(b, a);

    setUp([NSView class]);
    [parent transitionFromViewController: a toViewController: b options: 0 completionHandler: nil];
    checkOnlyInPlace(b, a);
}

static void testCrossfade(void) {
    setUp([NSView class]);
    transition(a, b, NSViewControllerTransitionCrossfade);
    CHECK(completions == 0);
    NSArray *during = @[a.view, b.view, other];
    CHECK([parent.view.subviews isEqualToArray: during]);
    CHECK([events isEqualToString: @"b+ a- "]);
    waitForCompletions(1);
    checkOnlyInPlace(b, a);
    CHECK([events isEqualToString: @"b+ a- b++ a-- "]);
    CHECK(a.view.alphaValue == 0 && NSEqualRects(a.view.frame, start));

    // And back: the view is opaque again.
    transition(b, a, NSViewControllerTransitionCrossfade);
    waitForCompletions(2);
    checkOnlyInPlace(a, b);
}

static void testSlide(Class viewClass, NSViewControllerTransitionOptions options, CGFloat x, CGFloat y) {
    setUp(viewClass);
    transition(a, b, options);
    CHECK(completions == 0);
    waitForCompletions(1);
    checkOnlyInPlace(b, a);
    CHECK(NSEqualRects(a.view.frame, NSOffsetRect(start, x, y)) && a.view.alphaValue == 1);
}

static void testBackBeforeTheEnd(NSViewControllerTransitionOptions options) {
    setUp([NSView class]);
    transition(a, b, NSViewControllerTransitionCrossfade);
    // Without a turn of the run loop in between, macOS leaves the view that comes back transparent.
    spin(0.05);
    transition(b, a, options);
    waitForCompletions(2);
    checkOnlyInPlace(a, b);
}

// A second transition from the same view before the first has ended: each message is sent once.
static void testAgainBeforeTheEnd(NSViewControllerTransitionOptions options) {
    setUp([NSView class]);
    transition(a, b, NSViewControllerTransitionCrossfade);
    transition(a, b, options);
    waitForCompletions(2);
    checkOnlyInPlace(b, a);
    CHECK([events isEqualToString: @"b+ a- b++ a-- "]);

    setUp([NSView class]);
    Child *c = child(@"c");
    [parent addChildViewController: c];
    transition(a, b, NSViewControllerTransitionCrossfade);
    transition(a, c, options);
    waitForCompletions(2);
    NSArray *expected = @[c.view, b.view, other];
    CHECK([parent.view.subviews isEqualToArray: expected]);
    NSArray *sorted = [[events componentsSeparatedByString: @" "] sortedArrayUsingSelector: @selector(compare:)];
    CHECK([[sorted componentsJoinedByString: @" "] isEqualToString: @" a- a-- b+ b++ c+ c++"]);
}

// The window goes away during the transition: the new view does not appear in the end.
static void testOrderOut(void) {
    setUp([NSView class]);
    transition(a, b, NSViewControllerTransitionCrossfade);
    [window orderOut: nil];
    waitForCompletions(1);
    checkOnlyInPlace(b, a);
    CHECK([events rangeOfString: @"b++"].location == NSNotFound && [events hasSuffix: @"a-- "]);
}

static void testDuration(void) {
    setUp([NSView class]);
    NSTimeInterval begin = [NSDate timeIntervalSinceReferenceDate];
    [NSAnimationContext beginGrouping];
    [[NSAnimationContext currentContext] setDuration: 1];
    transition(a, b, NSViewControllerTransitionCrossfade);
    [NSAnimationContext endGrouping];
    waitForCompletions(1);
    CHECK([NSDate timeIntervalSinceReferenceDate] - begin > 0.8);
}

static BOOL raises(NSViewController *from, NSViewController *to) {
    @try {
        transition(from, to, NSViewControllerTransitionNone);
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: NSInternalInconsistencyException];
    }
    return NO;
}

static void testWrongUse(void) {
    setUp([NSView class]);
    CHECK(raises(a, child(@"stranger")) && raises(child(@"stranger"), a) && raises(a, nil));
    CHECK(raises(b, a)); // b's view has no superview
    CHECK(a.view.superview == parent.view && completions == 0);
    // Nothing happens, and the handler is not called.
    transition(a, a, NSViewControllerTransitionNone);
    CHECK(a.view.superview == parent.view && completions == 0 && [events length] == 0);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        testNoEffect();
        testCrossfade();
        testSlide([NSView class], NSViewControllerTransitionSlideLeft, -100, 0);
        testSlide([NSView class], NSViewControllerTransitionSlideBackward, 100, 0);
        testSlide([NSView class], NSViewControllerTransitionSlideUp, 0, 60);
        testSlide([NSView class], NSViewControllerTransitionSlideDown, 0, -60);
        testSlide([FlippedView class], NSViewControllerTransitionSlideUp, 0, -60);
        testBackBeforeTheEnd(NSViewControllerTransitionCrossfade);
        testBackBeforeTheEnd(NSViewControllerTransitionNone);
        testAgainBeforeTheEnd(NSViewControllerTransitionCrossfade);
        testAgainBeforeTheEnd(NSViewControllerTransitionNone);
        testOrderOut();
        testDuration();
        testWrongUse();
    }
    printf(failures ? "FAIL: %d checks\n" : "PASS\n", failures);
    return failures != 0;
}
