/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// An observer registered on an array controller's arrangedObjects for a key path of its elements is unregistered
// from the elements when the controller replaces that array (-rearrangeObjects). The elements do not retain their
// observers, so a registration left behind pointed at the freed array: the next change of an element, or the next
// registration on it, messaged freed memory. GoPro Player's export settings nib has bindings through an array
// controller and crashed this way while loading.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

// The 32-bit Objective-C runtime (legacy ABI) neither synthesizes properties implicitly nor has an ivar for one that is
// not declared, so the instance variables and the @synthesize lines are explicit; the code then builds for both ABIs.
@interface ControllerItem : NSObject {
    NSString *_name;
}
@property(copy) NSString *name;
@end
@implementation ControllerItem
@synthesize name = _name;
- (void) dealloc {
    [_name release];
    [super dealloc];
}
@end

@interface ControllerObserver : NSObject {
    int _notifications;
}
@property int notifications;
@end
@implementation ControllerObserver
@synthesize notifications = _notifications;
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    self.notifications++;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        ControllerItem *item = [[ControllerItem alloc] init];
        item.name = @"a";
        NSArrayController *controller = [[NSArrayController alloc] init];
        [controller setContent: [NSMutableArray arrayWithObject: item]];
        ControllerObserver *observer = [[ControllerObserver alloc] init];

        @autoreleasepool {
            [[controller arrangedObjects] addObserver: observer forKeyPath: @"name" options: 0 context: NULL];
            // the old arranged array is released here, with the observer still registered on it
            [controller rearrangeObjects];
        }

        // before the fix the element still held the registration of the freed array
        item.name = @"b";
        expect(observer.notifications == 0, "the observer of the replaced arranged array is not notified");

        [[controller arrangedObjects] addObserver: observer forKeyPath: @"name" options: 0 context: NULL];
        item.name = @"c";
        expect(observer.notifications == 1, "an observer of the current arranged array is notified");
        [[controller arrangedObjects] removeObserver: observer forKeyPath: @"name"];
        item.name = @"d";
        expect(observer.notifications == 1, "a removed observer is not notified");

        // an operator path is refused by the array when it is added; releasing the array afterwards must not raise
        BOOL refused = NO;
        @try {
            [[controller arrangedObjects] addObserver: observer forKeyPath: @"@count" options: 0 context: NULL];
        } @catch (NSException *exception) {
            refused = YES;
        }
        expect(refused, "an operator path of the arranged array is refused");
        BOOL raised = NO;
        @try {
            [controller rearrangeObjects]; // releases the array that refused it
        } @catch (NSException *exception) {
            fprintf(stderr, "raised %s: %s\n", [[exception name] UTF8String], [[exception reason] UTF8String]);
            raised = YES;
        }
        expect(!raised, "releasing an array that refused an operator path does not raise");

        [controller release];
        [observer release];
        item.name = @"e";
    }
    printf("array controller arranged observers: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
