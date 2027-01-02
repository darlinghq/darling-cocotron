// Copyright (C) 2027 Lubos Dolezel
//
// The pages of a page controller: when the delegate is asked and told, and the indexes that are refused.
// Observed on macOS 10.14.4 and 26.7.3.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

static void expectString(int line, NSString *got, NSString *want) {
    if (![got isEqual: want]) {
        printf("FAIL %d:\n  got  %s\n  want %s\n", line, [got UTF8String], [want UTF8String]);
        failures++;
    }
}
#define EXPECT(got, want) expectString(__LINE__, got, want)
#define EXPECT_EXCEPTION(wanted, ...) do { \
        NSString *raised = nil; \
        @try { __VA_ARGS__; } @catch (NSException *e) { raised = [e name]; } \
        expectString(__LINE__, raised, wanted); \
    } while (0)

@interface PageDelegate : NSObject <NSPageControllerDelegate> {
  @public
    NSMutableString *log;
    int controllers;
}
@end

@implementation PageDelegate
- (NSString *) pageController: (NSPageController *) controller identifierForObject: (id) object {
    return @"page";
}

- (NSViewController *) pageController: (NSPageController *) controller viewControllerForIdentifier: (NSString *) identifier {
    NSViewController *page = [[[NSViewController alloc] initWithNibName: nil bundle: nil] autorelease];
    [page setView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease]];
    controllers++;
    return page;
}

- (void) pageController: (NSPageController *) controller prepareViewController: (NSViewController *) page withObject: (id) object {
    [page setRepresentedObject: object];
}

- (void) pageController: (NSPageController *) controller didTransitionToObject: (id) object {
    [log appendFormat: @"did %@ ", object];
}

- (void) pageControllerWillStartLiveTransition: (NSPageController *) controller {
    [log appendString: @"start "];
}

- (void) pageControllerDidEndLiveTransition: (NSPageController *) controller {
    [log appendString: @"end "];
}

- (void) observeValueForKeyPath: (NSString *) key ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    [log appendFormat: @"%@ ", key];
}
@end

static void runFor(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSPageController *controller = [[NSPageController alloc] init];
    PageDelegate *delegate = [[PageDelegate alloc] init];
    delegate->log = [NSMutableString string];
    [controller setView: view];
    [[window contentView] addSubview: view];
    [controller setDelegate: delegate];
    CHECK([[controller arrangedObjects] count] == 0 && [controller selectedIndex] == 0 && [controller selectedViewController] == nil);
    [controller setArrangedObjects: [NSArray arrayWithObjects: @"A", @"B", @"C", @"D", nil]];
    runFor(0.1);
    CHECK([controller selectedIndex] == 0 && [controller selectedViewController] != nil);

    [controller addObserver: delegate forKeyPath: @"selectedIndex" options: 0 context: NULL];
    [delegate->log setString: @""];
    [controller setSelectedIndex: 2];
    EXPECT(delegate->log, @"did C selectedIndex ");
    runFor(0.1);
    CHECK([[[controller selectedViewController] view] superview] == view);
    EXPECT_EXCEPTION(NSInternalInconsistencyException, [controller setSelectedIndex: 9]);
    EXPECT_EXCEPTION(NSInternalInconsistencyException, [controller setSelectedIndex: -1]);
    CHECK([controller selectedIndex] == 2);

    // the objects after the selected one are replaced
    [controller setSelectedIndex: 1];
    [delegate->log setString: @""];
    [controller navigateForwardToObject: @"N"];
    runFor(0.1);
    EXPECT([[controller arrangedObjects] componentsJoinedByString: @","], @"A,B,N");
    CHECK([controller selectedIndex] == 2);
    EXPECT(delegate->log, @"did N selectedIndex ");
    [controller completeTransition];

    [delegate->log setString: @""];
    [controller navigateBack: nil];
    runFor(1);
    [controller completeTransition];
    CHECK([controller selectedIndex] == 1);
    EXPECT(delegate->log, @"start did B selectedIndex end ");
    [controller navigateForward: nil];
    runFor(1);
    [controller completeTransition];
    CHECK([controller selectedIndex] == 2);
    [delegate->log setString: @""];
    [controller navigateForward: nil];
    runFor(0.5);
    CHECK([controller selectedIndex] == 2);
    EXPECT(delegate->log, @"");

    [controller setArrangedObjects: [NSArray arrayWithObject: @"Z"]];
    runFor(0.1);
    CHECK([controller selectedIndex] == 0);
    CHECK(delegate->controllers <= 3); // one identifier: the controllers are used again
    [controller removeObserver: delegate forKeyPath: @"selectedIndex"];
    [controller setDelegate: nil];
    [controller release];
    [delegate release];
    [window release];
    [pool drain];
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
