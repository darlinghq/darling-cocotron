// Copyright (C) 2026 Darling Developers
//
// Presenting and dismissing an NSViewController with an animator, as a sheet, as a modal window and as a popover.
//
// Documented: https://developer.apple.com/documentation/appkit/nsviewcontroller
//             https://developer.apple.com/documentation/appkit/nsviewcontrollerpresentationanimator
// Not documented, observed on macOS 26.7.3: the exceptions, that presenting a modal window returns at once, that a
// second sheet waits for the first, that closing a modal window or a popover dismisses the controller, that
// closing a sheet or stopping the modal session does not, that dismissing again during a dismissal is harmless, and the order of the calls.
//
// Build: clang -framework AppKit appkit-viewcontroller-presentation.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(cond) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); \
            failures++; \
        } \
    } while (0)

#define CHECK_RAISES(statement) \
    do { \
        NSString *name = nil; \
        @try { \
            statement; \
        } @catch (NSException *exception) { \
            name = [exception name]; \
        } \
        CHECK([name isEqual: NSInternalInconsistencyException]); \
    } while (0)

static NSMutableString *calls;

@interface Controller : NSViewController {
@public
    BOOL _dismissOnAppear;
    BOOL _dismissOnDisappear;
    BOOL _refusesClose;
}
@end

@implementation Controller
- (void) loadView {
    [self setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease]];
}
- (void) viewWillAppear {
    [super viewWillAppear];
    [calls appendString: @"willAppear "];
}
- (void) viewDidAppear {
    [super viewDidAppear];
    if (_dismissOnAppear)
        [self dismissController: nil];
}
- (void) viewWillDisappear {
    [super viewWillDisappear];
    if (_dismissOnDisappear)
        [self dismissController: nil];
}
- (BOOL) windowShouldClose: (NSWindow *) window {
    return !_refusesClose;
}
- (void) viewDidDisappear {
    [super viewDidDisappear];
    [calls appendString: @"didDisappear "];
}
- (void) presentViewController: (NSViewController *) controller
                      animator: (id<NSViewControllerPresentationAnimator>) animator
{
    [calls appendString: @"present "];
    [super presentViewController: controller animator: animator];
}
- (void) dismissViewController: (NSViewController *) controller {
    [calls appendString: @"dismiss "];
    [super dismissViewController: controller];
}
@end

static int liveAnimators;

@interface Animator : NSObject <NSViewControllerPresentationAnimator>
@end

@implementation Animator
- (instancetype) init {
    liveAnimators++;
    return [super init];
}
- (void) dealloc {
    liveAnimators--;
    [super dealloc];
}
- (void) animatePresentationOfViewController: (NSViewController *) controller
                          fromViewController: (NSViewController *) fromController
{
    CHECK([controller presentingViewController] == fromController);
    CHECK([[fromController presentedViewControllers] containsObject: controller]);
    [[fromController view] addSubview: [controller view]];
}
- (void) animateDismissalOfViewController: (NSViewController *) controller
                       fromViewController: (NSViewController *) fromController
{
    CHECK([controller presentingViewController] == fromController);
    CHECK([[fromController presentedViewControllers] containsObject: controller]);
    [[controller view] removeFromSuperview];
}
@end

static void spin(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: end
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [pool release];
    }
}

// Runs the event loop until the condition holds, at most 5 seconds.
#define WAIT_FOR(cond) \
    do { \
        for (int i = 0; i < 50 && !(cond); i++) \
            spin(0.1); \
        CHECK(cond); \
    } while (0)

static void later(double seconds, void (^block)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(),
                   block);
}

static BOOL isGone(NSViewController *root, NSViewController *controller) {
    return [controller presentingViewController] == nil &&
           ![[root presentedViewControllers] containsObject: controller];
}

static BOOL isPresented(NSViewController *root, NSViewController *controller) {
    return [controller presentingViewController] == root &&
           [[root presentedViewControllers] containsObject: controller];
}

static void testAnimator(NSViewController *root) {
    Controller *controller = [[Controller new] autorelease];
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    CHECK([[root presentedViewControllers] count] == 0);
    CHECK([controller presentingViewController] == nil);
    [calls setString: @""];
    [root presentViewController: controller animator: [[Animator new] autorelease]];
    CHECK([calls isEqual: @"present willAppear "]);
    CHECK(isPresented(root, controller));
    [pool release];
    CHECK(liveAnimators == 1);

    pool = [NSAutoreleasePool new];
    CHECK_RAISES([root presentViewController: controller animator: [[Animator new] autorelease]]);
    [calls setString: @""];
    [controller dismissController: nil];
    CHECK([calls isEqual: @"dismiss didDisappear "]);
    CHECK([controller presentingViewController] == nil && [[root presentedViewControllers] count] == 0);
    [pool release];
    CHECK(liveAnimators == 0);

    CHECK_RAISES([root dismissViewController: controller]);
    [controller dismissController: nil];
}

static void testDismissDuringDismissal(NSViewController *root) {
    for (int style = 0; style < 4; style++) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        Controller *controller = [[Controller new] autorelease];
        controller->_dismissOnDisappear = YES;
        if (style == 0)
            [root presentViewController: controller animator: [[Animator new] autorelease]];
        else if (style == 1)
            [root presentViewControllerAsSheet: controller];
        else if (style == 2)
            [root presentViewController: controller
                asPopoverRelativeToRect: NSMakeRect(10, 10, 20, 20)
                                 ofView: [root view]
                          preferredEdge: NSRectEdgeMaxY
                               behavior: NSPopoverBehaviorApplicationDefined];
        else
            [root presentViewControllerAsModalWindow: controller];
        if (style == 3) {
            later(0.5, ^{ [root dismissViewController: controller]; });
            spin(1.5);
        } else {
            spin(0.5);
            [root dismissViewController: controller];
            spin(0.5);
        }
        CHECK(isGone(root, controller));
        CHECK([[[root view] window] attachedSheet] == nil && [NSApp modalWindow] == nil);
        [pool release];
    }
    CHECK(liveAnimators == 0);
}

static void testSheet(NSViewController *root) {
    Controller *controller = [[Controller new] autorelease];
    NSWindow *parent = [[root view] window];

    [controller setPreferredContentSize: NSMakeSize(300, 250)];
    [root presentViewControllerAsSheet: controller];
    WAIT_FOR(NSEqualSizes([[controller view] frame].size, NSMakeSize(300, 250)));
    NSWindow *sheet = [[controller view] window];
    CHECK(isPresented(root, controller) && sheet != nil && [parent attachedSheet] == sheet);
    CHECK([sheet contentViewController] == controller);
    CHECK([sheet delegate] == (id) controller);

    // The second and third sheets wait; a waiting one can be dismissed.
    Controller *second = [[Controller new] autorelease];
    Controller *third = [[Controller new] autorelease];
    [root presentViewControllerAsSheet: second];
    [root presentViewControllerAsSheet: third];
    CHECK(isPresented(root, second) && isPresented(root, third));
    CHECK([parent attachedSheet] == sheet && ![[[second view] window] isVisible]);
    [root dismissViewController: second];
    CHECK(isGone(root, second) && [parent attachedSheet] == sheet);
    [root dismissViewController: controller];
    CHECK(isGone(root, controller));
    WAIT_FOR([parent attachedSheet] != nil && [parent attachedSheet] == [[third view] window]);
    [root dismissViewController: third];
    WAIT_FOR([parent attachedSheet] == nil);

    // -performClose: does nothing to a sheet; -close ends it, but does not dismiss the controller.
    Controller *closed = [[Controller new] autorelease];
    Controller *next = [[Controller new] autorelease];
    [root presentViewControllerAsSheet: closed];
    spin(1);
    NSWindow *closing = [[closed view] window];
    [closing performClose: nil];
    spin(0.5);
    CHECK(isPresented(root, closed) && [parent attachedSheet] == closing && [closing isVisible]);
    [closing close];
    WAIT_FOR([parent attachedSheet] == nil);
    [root presentViewControllerAsSheet: next];
    WAIT_FOR([parent attachedSheet] != nil && [parent attachedSheet] == [[next view] window]);
    CHECK(isPresented(root, closed) && ![closing isVisible]);
    [root dismissViewController: closed];
    CHECK(isGone(root, closed) && [parent attachedSheet] == [[next view] window]);
    [root dismissViewController: next];
    WAIT_FOR([parent attachedSheet] == nil);
    Controller *early = [[Controller new] autorelease];
    early->_dismissOnAppear = YES;
    [root presentViewControllerAsSheet: early];
    WAIT_FOR(isGone(root, early) && [parent attachedSheet] == nil);
    // Without a window it raises, and the controller stays presented.
    Controller *detached = [[Controller new] autorelease];
    Controller *lost = [[Controller new] autorelease];
    CHECK_RAISES([detached presentViewControllerAsSheet: lost]);
    CHECK(isPresented(detached, lost));
}

static void testModalWindow(NSViewController *root) {
    Controller *controller = [[Controller new] autorelease];
    __block BOOL modal = NO;

    [controller setTitle: @"Title"];
    later(1, ^{
        modal = [NSApp modalWindow] == [[controller view] window];
        [root dismissViewController: controller];
    });
    [root presentViewControllerAsModalWindow: controller];
    // The call does not wait for the dismissal.
    NSWindow *window = [[controller view] window];
    CHECK(isPresented(root, controller) && [window isVisible]);
    CHECK([[window title] isEqual: @"Title"] && [window delegate] == (id) controller);
    CHECK([window styleMask] ==
          (NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable));
    spin(2);
    CHECK(modal && isGone(root, controller) && [NSApp modalWindow] == nil && ![window isVisible]);

    // Closing the window dismisses, unless the controller refuses.
    for (int way = 0; way < 2; way++) {
        Controller *closed = [[Controller new] autorelease];
        later(1, ^{
            NSWindow *closing = [[closed view] window];
            CHECK([[closing title] isEqual: @"Untitled"]);
            closed->_refusesClose = YES;
            [closing performClose: nil];
            CHECK(isPresented(root, closed));
            closed->_refusesClose = NO;
            if (way == 0)
                [closing performClose: nil];
            else
                [closing close];
        });
        [root presentViewControllerAsModalWindow: closed];
        spin(2);
        CHECK(isGone(root, closed) && [NSApp modalWindow] == nil);
    }

    // The session can stop without a dismissal.
    Controller *stopped = [[Controller new] autorelease];
    later(1, ^{ [NSApp stopModal]; });
    [root presentViewControllerAsModalWindow: stopped];
    spin(2);
    CHECK(isPresented(root, stopped) && [NSApp modalWindow] == nil && [[[stopped view] window] isVisible]);
    [root dismissViewController: stopped];
    CHECK(isGone(root, stopped));

    // The first of two modal windows is dismissed first.
    Controller *outer = [[Controller new] autorelease];
    Controller *inner = [[Controller new] autorelease];
    later(0.5, ^{ [root presentViewControllerAsModalWindow: inner]; });
    later(1.5, ^{
        CHECK([NSApp modalWindow] == [[inner view] window]);
        [root dismissViewController: outer];
        CHECK([NSApp modalWindow] == [[inner view] window]);
    });
    later(2.5, ^{ [root dismissViewController: inner]; });
    [root presentViewControllerAsModalWindow: outer];
    spin(4);
    CHECK(isGone(root, outer) && isGone(root, inner) && [NSApp modalWindow] == nil);

    // The presenter stays alive while its window is up.
    Controller *orphan = [[Controller new] autorelease];
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    Controller *presenter = [Controller new];
    [presenter presentViewControllerAsModalWindow: orphan];
    [presenter release];
    [pool release];
    CHECK([orphan presentingViewController] != nil);
    later(1, ^{ [[[orphan view] window] performClose: nil]; });
    spin(2);
    CHECK([orphan presentingViewController] == nil && [NSApp modalWindow] == nil);
}

@interface PopoverController : Controller <NSPopoverDelegate> {
@public
    NSPopover *_shown;
}
@end

@implementation PopoverController
- (void) popoverDidShow: (NSNotification *) notification {
    _shown = [notification object];
}
@end

static void testPopover(NSViewController *root) {
    for (int way = 0; way < 3; way++) {
        PopoverController *controller = [[PopoverController new] autorelease];
        [root presentViewController: controller
            asPopoverRelativeToRect: NSMakeRect(10, 10, 20, 20)
                             ofView: [root view]
                      preferredEdge: NSRectEdgeMaxY
                           behavior: NSPopoverBehaviorApplicationDefined];
        spin(1);
        CHECK(isPresented(root, controller));
        CHECK([[[controller view] window] isVisible]);
        CHECK([controller->_shown contentViewController] == controller);
        if (way == 0)
            [controller->_shown performClose: nil];
        else if (way == 1)
            [controller->_shown close];
        else
            [root dismissViewController: controller];
        spin(1);
        CHECK(isGone(root, controller));
        CHECK(![[[controller view] window] isVisible]);
    }
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    // A modal session that does not end would hang the test.
    alarm(80);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    calls = [NSMutableString new];
    Controller *root = [[Controller new] autorelease];
    NSWindow *window = [NSWindow windowWithContentViewController: root];
    [window setReleasedWhenClosed: NO];
    [window setContentSize: NSMakeSize(500, 400)];
    [window makeKeyAndOrderFront: nil];
    spin(0.5);

    testAnimator(root);
    testDismissDuringDismissal(root);
    testSheet(root);
    testModalWindow(root);
    testPopover(root);

    fprintf(stderr, failures ? "%d failed\n" : "PASS\n", failures);
    [pool release];
    return failures != 0;
}
