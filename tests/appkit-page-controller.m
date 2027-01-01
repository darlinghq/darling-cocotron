// CFLAGS: -fno-objc-arc -framework AppKit
// NSPageController: selection, history and the delegate calls that the public
// documentation describes. Nothing here needs a display.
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
@interface Sender : NSObject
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

int main(void) {
    @autoreleasepool {
        calls = [NSMutableString string];
        testSelectionAndHistory();
        testObserving();
        printf("PASS: page controller\n");
    }
    return 0;
}
