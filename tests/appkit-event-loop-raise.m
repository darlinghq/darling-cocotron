/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// The main event loop of an application catches the exceptions of what it runs, tells -reportException: and goes on:
// for an event, for the update of the windows that follows it, for a source of the run loop, and for work that the run
// loop does while the application is still launching. Events arrive after it, and what was autoreleased before the
// exception is released.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static NSString *const kReason = @"expected by the test";
static NSString *step;
static NSMutableArray *reported;
static NSMutableSet *raised;
static NSMutableSet *followed;
static NSMutableSet *released;

@interface Autoreleased : NSObject {
    NSString *_step;
}
@end

@implementation Autoreleased
- (id) init {
    if ((self = [super init]) != nil)
        _step = [step copy];
    return self;
}

- (void) dealloc {
    [released addObject: _step];
    [_step release];
    [super dealloc];
}
@end

// Once in each step: macOS updates the windows again at once after an exception in the update.
static void raiseInStep(NSString *wanted) {
    if (![step isEqualToString: wanted] || [raised containsObject: wanted])
        return;
    [raised addObject: wanted];
    [[[Autoreleased alloc] init] autorelease];
    [NSException raise: NSGenericException format: @"%@", kReason];
}

@interface RaisingApplication : NSApplication
@end

@implementation RaisingApplication
- (void) reportException: (NSException *) exception {
    [reported addObject: [NSString stringWithFormat: @"%@: %@", step, [exception reason]]];
}

- (void) sendEvent: (NSEvent *) event {
    if ([event type] == NSEventTypeApplicationDefined) {
        if ([raised containsObject: step])
            [followed addObject: step];
        raiseInStep(@"event");
    }
    [super sendEvent: event];
}
@end

@interface Steps : NSObject
@end

@implementation Steps
- (void) willUpdate: (NSNotification *) note {
    raiseInStep(@"update");
}

- (void) source: (id) unused {
    raiseInStep(@"source");
}

- (void) post {
    [NSApp postEvent: [NSEvent otherEventWithType: NSEventTypeApplicationDefined location: NSZeroPoint modifierFlags: 0
                                        timestamp: 0 windowNumber: 0 context: nil subtype: 0 data1: 0 data2: 0]
             atStart: NO];
}

// Each step takes two ticks: what raises, then an event after it.
- (void) next: (NSTimer *) timer {
    NSArray *steps = [NSArray arrayWithObjects: @"launch", @"event", @"update", @"source", nil];
    static NSUInteger tick;
    BOOL ok = YES;

    if (++tick < 2 * [steps count]) {
        if (tick % 2 == 0) {
            [step release];
            step = [[steps objectAtIndex: tick / 2] copy];
            if ([step isEqualToString: @"source"])
                [self performSelector: @selector(source:) withObject: nil afterDelay: 0];
        }
        [self post];
        return;
    }
    if (tick == 2 * [steps count])
        return;
    for (NSString *wanted in steps) {
        const char *name = [wanted UTF8String];
        BOOL found = [reported containsObject: [NSString stringWithFormat: @"%@: %@", wanted, kReason]];
        BOOL next = [followed containsObject: wanted];
        BOOL drained = [released containsObject: wanted];
        printf("%s: an exception (%s) is reported\n", found ? "ok" : "FAIL", name);
        printf("%s: an event arrives after it (%s)\n", next ? "ok" : "FAIL", name);
        printf("%s: an autoreleased object is released (%s)\n", drained ? "ok" : "FAIL", name);
        ok = ok && found && next && drained;
    }
    printf(ok ? "PASS\n" : "FAIL\n");
    fflush(stdout);
    exit(ok ? 0 : 1);
}
@end

static void launchTimer(CFRunLoopTimerRef timer, void *info) {
    raiseInStep(@"launch");
}

int main(void) {
    @autoreleasepool {
        [RaisingApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyProhibited];
        reported = [NSMutableArray new];
        raised = [NSMutableSet new];
        followed = [NSMutableSet new];
        released = [NSMutableSet new];
        step = [@"launch" copy];
        Steps *steps = [Steps new];
        [[NSNotificationCenter defaultCenter] addObserver: steps
                                                 selector: @selector(willUpdate:)
                                                     name: NSApplicationWillUpdateNotification
                                                   object: nil];
        // Due as soon as anything turns the run loop.
        CFRunLoopAddTimer(CFRunLoopGetMain(),
                          CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent(), 0, 0, 0, launchTimer, NULL),
                          kCFRunLoopCommonModes);
        [NSTimer scheduledTimerWithTimeInterval: 0.5 target: steps selector: @selector(next:) userInfo: nil repeats: YES];
        [NSApp run];
    }
    return 1;
}
