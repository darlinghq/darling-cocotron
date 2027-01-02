// CFLAGS: -fno-objc-arc -framework AppKit
// NSPageController: selection, history and the delegate calls that the public
// documentation describes. The view controller part needs a display (a private
// Xvfb will do), also for the windows it orders front; the rest does not.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static void expect(BOOL condition, const char *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message);
        exit(1);
    }
}

static NSMutableString *calls;

static void expectCalls(NSString *wanted, const char *message) {
    if (![calls isEqualToString: wanted])
        fprintf(stderr, "calls: '%s', wanted '%s'\n", [calls UTF8String], [wanted UTF8String]);
    expect([calls isEqualToString: wanted], message);
    [calls setString: @""];
}

@interface Delegate : NSObject <NSPageControllerDelegate>
@end

@implementation Delegate
- (void) pageControllerWillStartLiveTransition: (NSPageController *) pc {
    [calls appendString: @"W"];
}
- (void) pageController: (NSPageController *) pc didTransitionToObject: (id) object {
    [calls appendFormat: @"T(%@)", object];
}
- (void) pageControllerDidEndLiveTransition: (NSPageController *) pc {
    [calls appendString: @"E"];
    [pc completeTransition];
}
@end

// Answers every value a control could be asked for with the same number.
@interface Sender : NSObject {
    NSInteger _value;
}
@property NSInteger value;
@end

@implementation Sender
@synthesize value = _value;
- (NSInteger) selectedSegment { return _value; }
- (NSInteger) indexOfSelectedItem { return _value; }
- (NSInteger) integerValue { return _value; }
- (NSInteger) tag { return _value; }
@end

static BOOL inRange(NSPageController *pc) {
    return [pc selectedIndex] >= 0 && [pc selectedIndex] < (NSInteger) [[pc arrangedObjects] count];
}

@interface Observer : NSObject {
  @public
    int index, objects;
}
@end

@implementation Observer
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object
                         change: (NSDictionary *) change context: (void *) context {
    if ([keyPath isEqualToString: @"selectedIndex"])
        index++;
    else
        objects++;
}
@end

static void expectChanges(Observer *observer, int index, int objects, const char *message) {
    expect(observer->index == index && observer->objects == objects, message);
    observer->index = observer->objects = 0;
}

static void testObserving(void) {
    NSPageController *pc = [[NSPageController alloc] initWithNibName: nil bundle: nil];
    Observer *observer = [[[Observer alloc] init] autorelease];
    [pc setArrangedObjects: @[ @"a", @"b", @"c" ]];
    [pc setSelectedIndex: 0];
    [pc addObserver: observer forKeyPath: @"selectedIndex" options: 0 context: NULL];
    [pc addObserver: observer forKeyPath: @"arrangedObjects" options: 0 context: NULL];
    [pc setSelectedIndex: 2];
    expectChanges(observer, 1, 0, "setSelectedIndex is observed once");
    [pc navigateBack: nil];
    expectChanges(observer, 1, 0, "navigateBack is observed once");
    [pc navigateForward: nil];
    expectChanges(observer, 1, 0, "navigateForward is observed once");
    [pc setSelectedIndex: 0];
    expectChanges(observer, 1, 0, "back to the start");
    [pc navigateForwardToObject: @"d"];
    expectChanges(observer, 1, 1, "navigateForwardToObject is observed once per key");
    [pc setArrangedObjects: @[ @"x" ]];
    expectChanges(observer, 1, 1, "a clamped index is observed once");
    [pc removeObserver: observer forKeyPath: @"selectedIndex"];
    [pc removeObserver: observer forKeyPath: @"arrangedObjects"];
    [pc release];
}

static void testSelectionAndHistory(void) {
    NSPageController *pc = [[NSPageController alloc] initWithNibName: nil bundle: nil];
    Delegate *delegate = [[Delegate alloc] init];
    Sender *sender = [[[Sender alloc] init] autorelease];

    // -delegate may autorelease what it returns, so the pool ends before the release.
    @autoreleasepool {
        expect([pc transitionStyle] == NSPageControllerTransitionStyleStackHistory, "default style is stack history");
        [pc setTransitionStyle: NSPageControllerTransitionStyleStackBook];
        expect([pc transitionStyle] == NSPageControllerTransitionStyleStackBook, "style is kept");
        [pc setDelegate: delegate];
        expect([pc delegate] == delegate, "delegate is kept");

        expect([[pc arrangedObjects] count] == 0, "no arranged objects at first");
        // Nothing to select: these must only not crash.
        [pc navigateForward: nil];
        [pc navigateBack: nil];
        sender.value = 1;
        [pc takeSelectedIndexFrom: sender];

        NSMutableArray *objects = [NSMutableArray arrayWithObjects: @"a", @"b", @"c", nil];
        [pc setArrangedObjects: objects];
        [objects removeAllObjects];
        expect([[pc arrangedObjects] isEqual: (@[ @"a", @"b", @"c" ])], "arranged objects are copied");
        expect(inRange(pc), "an object is selected");

        [pc setSelectedIndex: 1];
        expect([pc selectedIndex] == 1, "index is set");
        [calls setString: @""];
        [[pc animator] setSelectedIndex: 2];
        expectCalls(@"", "the animator calls no delegate method");
        expect([pc selectedIndex] == 2, "index is set through the animator");
        [pc setSelectedIndex: 1];
        [calls setString: @""];

        [pc navigateBack: nil];
        expect([pc selectedIndex] == 0, "navigateBack goes back");
        expectCalls(@"WT(a)E", "navigateBack is a live transition");
        [pc navigateForward: nil];
        expect([pc selectedIndex] == 1, "navigateForward goes forward");
        expectCalls(@"WT(b)E", "navigateForward is a live transition");
        sender.value = 2;
        [pc takeSelectedIndexFrom: sender];
        expect([pc selectedIndex] == 2, "takeSelectedIndexFrom takes the sender's index");
        expectCalls(@"WT(c)E", "takeSelectedIndexFrom is a live transition");

        [pc navigateForward: nil];
        expect([pc selectedIndex] == 2, "navigateForward stops at the end");

        [pc setSelectedIndex: 0];
        [pc navigateForwardToObject: @"d"];
        expect([[pc arrangedObjects] isEqual: (@[ @"a", @"d" ])], "navigateForwardToObject drops the forward history");
        expect([pc selectedIndex] == 1, "navigateForwardToObject selects the object");
        [pc setArrangedObjects: @[ @"x" ]];
        expect([pc selectedIndex] == 0, "a shorter list keeps the index in range");
        [pc setArrangedObjects: @[]];
        [pc navigateForwardToObject: @"y"];
        expect([[pc arrangedObjects] isEqual: @[ @"y" ]] && [pc selectedIndex] == 0,
               "navigateForwardToObject starts an empty history");
    }
    [delegate release];
    expect([pc delegate] == nil, "delegate is weak");
    [pc setSelectedIndex: 0];
    [pc release];
}

// Makes a controller per identifier: the object's first letter.
@interface IdentifierDelegate : NSObject <NSPageControllerDelegate> {
    NSInteger _made;
}
@property NSInteger made;
@end

@implementation IdentifierDelegate
@synthesize made = _made;
- (NSString *) pageController: (NSPageController *) pc identifierForObject: (id) object {
    [calls appendString: @"I"];
    return [object substringToIndex: 1];
}
- (NSViewController *) pageController: (NSPageController *) pc viewControllerForIdentifier: (NSString *) identifier {
    [calls appendString: @"V"];
    self.made++;
    return [[[NSViewController alloc] initWithNibName: nil bundle: nil] autorelease];
}
@end

@interface PreparingDelegate : IdentifierDelegate {
    id _prepared;
}
@property(retain) id prepared;
@end

@implementation PreparingDelegate
@synthesize prepared = _prepared;
- (void) dealloc {
    [_prepared release];
    [super dealloc];
}
- (void) pageController: (NSPageController *) pc
  prepareViewController: (NSViewController *) viewController
             withObject: (id) object {
    [calls appendString: @"P"];
    self.prepared = object;
}
@end

@interface FramingDelegate : IdentifierDelegate
@end

@implementation FramingDelegate
- (NSRect) pageController: (NSPageController *) pc frameForObject: (id) object {
    return NSMakeRect(5, 6, 70, 80);
}
@end

static BOOL showsOnly(NSPageController *pc, NSViewController *controller) {
    return [[pc childViewControllers] isEqual: @[ controller ]] && [[[pc view] subviews] isEqual: @[ [controller view] ]];
}

// A controller was prepared, and made first only if none was kept.
static void expectPrepared(BOOL made, const char *message) {
    expect([calls rangeOfString: @"P"].length == 1, message);
    expect(([calls rangeOfString: @"V"].length == 1) == made, message);
    [calls setString: @""];
}

// Selects the second object while the first one's controller is being made.
@interface JumpingDelegate : IdentifierDelegate
@end

@implementation JumpingDelegate
- (NSViewController *) pageController: (NSPageController *) pc viewControllerForIdentifier: (NSString *) identifier {
    if ([identifier isEqualToString: @"a"])
        [pc setSelectedIndex: 1];
    return [super pageController: pc viewControllerForIdentifier: identifier];
}
@end

static void testViewSetLateAndReentrancy(void) {
    NSPageController *pc = [[NSPageController alloc] initWithNibName: nil bundle: nil];
    NSView *first = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
    NSView *second = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 150)] autorelease];
    JumpingDelegate *jumping = [[[JumpingDelegate alloc] init] autorelease];

    @autoreleasepool {
        [pc setDelegate: jumping];
        [pc setArrangedObjects: @[ @"c1", @"b1", @"a1" ]];
        [pc setSelectedIndex: 2];
        NSViewController *shown = [pc selectedViewController];
        expect([pc selectedIndex] == 1 && [[shown representedObject] isEqual: @"b1"],
               "the selection made inside the callback wins");
        [pc setView: first];
        expect(showsOnly(pc, shown), "a view set late shows the selection");
        [pc setView: second];
        expect(showsOnly(pc, shown) && [[first subviews] count] == 0, "a new view takes it over");
        [calls setString: @""];
    }
    [pc release];
}

// Selects the target, once, when its view has loaded or is about to disappear.
@interface JumpyController : NSViewController {
    NSPageController *_pages;
    NSInteger _target;
}
@property(assign) NSPageController *pages;
@property NSInteger target;
@end

@implementation JumpyController
@synthesize pages = _pages, target = _target;
- (void) jump {
    NSPageController *pc = _pages;
    _pages = nil;
    [pc setSelectedIndex: _target];
}
- (void) loadView {
    self.view = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
}
- (void) viewDidLoad {
    [super viewDidLoad];
    [self jump];
}
- (void) viewWillDisappear {
    [super viewWillDisappear];
    [self jump];
}
@end

// Makes a JumpyController for "a", armed from the start only if asked to.
@interface JumpyDelegate : IdentifierDelegate {
    BOOL _armed;
}
@property BOOL armed;
@end

@implementation JumpyDelegate
@synthesize armed = _armed;
- (NSViewController *) pageController: (NSPageController *) pc viewControllerForIdentifier: (NSString *) identifier {
    if (![identifier isEqualToString: @"a"])
        return [super pageController: pc viewControllerForIdentifier: identifier];
    JumpyController *controller = [[[JumpyController alloc] initWithNibName: nil bundle: nil] autorelease];
    controller.pages = _armed ? pc : nil;
    controller.target = 2;
    return controller;
}
@end

static NSPageController *pagesWith(id<NSPageControllerDelegate> delegate, NSArray *objects) {
    NSPageController *pc = [[[NSPageController alloc] initWithNibName: nil bundle: nil] autorelease];
    [pc setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease]];
    [pc setDelegate: delegate];
    [pc setArrangedObjects: objects];
    // Never released. A view is told that it disappears only in a visible window.
    NSWindow *window = [[NSWindow alloc] initWithContentRect: [[pc view] frame] styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
    [[window contentView] addSubview: [pc view]];
    [window orderFront: nil];
    return pc;
}

static void expectShows(NSPageController *pc, NSInteger index, const char *message) {
    NSViewController *shown = [pc selectedViewController];
    expect([pc selectedIndex] == index && showsOnly(pc, shown) &&
                   [[shown representedObject] isEqual: [[pc arrangedObjects] objectAtIndex: index]],
           message);
}

// The child selects while being replaced (a third object, or its own again) or loaded.
static void testSelectionByChild(void) {
    JumpyDelegate *delegate = [[[JumpyDelegate alloc] init] autorelease];
    for (NSInteger target = 0; target <= 2; target += 2) {
        @autoreleasepool {
            NSPageController *pc = pagesWith(delegate, @[ @"a1", @"b1", @"c1" ]);
            [pc setSelectedIndex: 1];
            [pc setSelectedIndex: 0];
            JumpyController *leaving = (JumpyController *) [pc selectedViewController];
            leaving.pages = pc;
            leaving.target = target;
            [pc setSelectedIndex: 1];
            expect(leaving.pages == nil, "the child was told that it disappears");
            expectShows(pc, target, "the selection made while disappearing wins");
        }
    }
    @autoreleasepool {
        JumpyDelegate *delegate = [[[JumpyDelegate alloc] init] autorelease];
        delegate.armed = YES;
        NSPageController *pc = pagesWith(delegate, @[ @"b1", @"a1", @"c1" ]);
        [pc setSelectedIndex: 1];
        expectShows(pc, 2, "the selection made while loading the view wins");
    }
}

static void testViewControllers(void) {
    [NSApplication sharedApplication];
    NSPageController *pc = [[NSPageController alloc] initWithNibName: nil bundle: nil];
    PreparingDelegate *delegate = [[[PreparingDelegate alloc] init] autorelease];
    IdentifierDelegate *plain = [[[IdentifierDelegate alloc] init] autorelease];
    FramingDelegate *framing = [[[FramingDelegate alloc] init] autorelease];
    NSViewController *last = nil;

    @autoreleasepool {
        [pc setDelegate: delegate];
        [pc setArrangedObjects: @[ @"a1", @"a2", @"b1" ]];
        [pc setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease]];
        [pc setSelectedIndex: 1];
        [pc setSelectedIndex: 0];
        NSViewController *a = [pc selectedViewController];
        expect(a != nil, "a view controller is selected");
        expect(showsOnly(pc, a), "its view is shown");
        expect(NSEqualRects([[a view] frame], [[pc view] bounds]), "it fills the page view");
        [calls setString: @""];

        [pc setSelectedIndex: 1];
        expectPrepared(NO, "the same identifier reuses the controller");
        expect([pc selectedViewController] == a && [delegate.prepared isEqual: @"a2"], "and prepares it");
        [pc setSelectedIndex: 2];
        expectPrepared(YES, "a new identifier makes a controller");
        NSViewController *b = [pc selectedViewController];
        expect(b != a && showsOnly(pc, b), "the new controller replaces the old one");
        expect([a parentViewController] == nil && [[a view] superview] == nil, "the old one is detached");
        [pc setSelectedIndex: 0];
        expectPrepared(NO, "a cached controller is used again");
        [pc setSelectedIndex: 2];
        expectPrepared(NO, "each identifier has its controller");
        expect([pc selectedViewController] == b && delegate.made == 2, "two controllers in all");

        [[b view] setFrame: NSMakeRect(10, 20, 100, 50)];
        [pc setSelectedIndex: 0];
        expect(NSEqualRects([[a view] frame], NSMakeRect(10, 20, 100, 50)), "all objects share one frame");

        [pc setDelegate: plain];
        [pc setSelectedIndex: 1];
        NSViewController *other = [pc selectedViewController];
        expect(showsOnly(pc, other), "a new delegate's selection is shown");
        expect([[other representedObject] isEqual: @"a2"], "without prepare the object is represented");

        [pc setDelegate: framing];
        [pc setSelectedIndex: 2];
        expect(NSEqualRects([[[pc selectedViewController] view] frame], NSMakeRect(5, 6, 70, 80)),
               "the delegate's frame is used");

        [pc setArrangedObjects: @[]];
        [pc navigateForwardToObject: @"c1"];
        last = [[pc selectedViewController] retain];
        expect(last != nil && showsOnly(pc, last), "navigateForwardToObject shows a controller");
    }
    [pc release];
    expect([last parentViewController] == nil && [[last view] superview] == nil, "dealloc detaches the controller");
    [last release];
}

int main(void) {
    @autoreleasepool {
        calls = [NSMutableString string];
        testSelectionAndHistory();
        testObserving();
        testViewControllers();
        testViewSetLateAndReentrancy();
        testSelectionByChild();
        printf("PASS: page controller\n");
    }
    return 0;
}
