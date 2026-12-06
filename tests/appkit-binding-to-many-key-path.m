// Copyright (C) 2026 Lubos Dolezel
//
// Bindings whose key path runs through an NSArray property of the bound object, like a popup button's
// contentObjects bound to "items.value" and contentValues bound to "items.title" on a plain model: the
// binding must follow the array being replaced, an element changing and the array being mutated, and must
// stop observing when it is unbound (Foundation refuses to observe a key path inside a plain NSArray, so
// the binding observes the array property and the elements itself).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

@interface Choice : NSObject {
@public
    NSString *title;
    NSString *value;
}
@property (copy) NSString *title;
@property (copy) NSString *value;
@end
@implementation Choice
@synthesize title, value;
+ (Choice *) choiceWithTitle: (NSString *) t value: (NSString *) v {
    Choice *c = [[[Choice alloc] init] autorelease];
    c.title = t;
    c.value = v;
    return c;
}
@end

@interface Model : NSObject {
    NSArray *items;
}
@property (copy) NSArray *items;
@end
@implementation Model
@synthesize items;
@end

static void settle(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
}

static NSString *joined(NSPopUpButton *popup) {
    return [[popup itemTitles] componentsJoinedByString: @","];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        Model *model = [[Model alloc] init];
        [model setItems: [NSArray arrayWithObjects: [Choice choiceWithTitle: @"Swift" value: @"swift"],
                                                    [Choice choiceWithTitle: @"Objective-C" value: @"objc"], nil]];
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 25) pullsDown: NO];
        [popup bind: NSContentBinding toObject: model withKeyPath: @"items" options: nil];
        [popup bind: NSContentObjectsBinding toObject: model withKeyPath: @"items.value" options: nil];
        [popup bind: NSContentValuesBinding toObject: model withKeyPath: @"items.title" options: nil];
        settle();
        CHECK([joined(popup) isEqualToString: @"Swift,Objective-C"]);

        [model setItems: [NSArray arrayWithObjects: [Choice choiceWithTitle: @"Swift" value: @"swift"],
                                                    [Choice choiceWithTitle: @"C" value: @"c"],
                                                    [Choice choiceWithTitle: @"C++" value: @"cpp"], nil]];
        settle();
        CHECK([joined(popup) isEqualToString: @"Swift,C,C++"]);

        [(Choice *) [[model items] objectAtIndex: 1] setTitle: @"Plain C"];
        settle();
        CHECK([joined(popup) isEqualToString: @"Swift,Plain C,C++"]);

        [[model mutableArrayValueForKey: @"items"] addObject: [Choice choiceWithTitle: @"Rust" value: @"rust"]];
        settle();
        CHECK([joined(popup) isEqualToString: @"Swift,Plain C,C++,Rust"]);

        // The old elements are no longer observed
        Choice *last = [[model items] lastObject];
        [model setItems: [NSArray arrayWithObject: [Choice choiceWithTitle: @"One" value: @"1"]]];
        settle();
        CHECK([joined(popup) isEqualToString: @"One"]);
        CHECK([last observationInfo] == nil);

        // Unbinding stops observing the model and its elements
        Choice *only = [[model items] objectAtIndex: 0];
        [popup unbind: NSContentValuesBinding];
        [popup unbind: NSContentObjectsBinding];
        [popup unbind: NSContentBinding];
        settle();
        CHECK([only observationInfo] == nil);
        CHECK([model observationInfo] == nil);
        [only setTitle: @"Changed"];
        [model setItems: [NSArray array]];
        settle();
        CHECK([joined(popup) isEqualToString: @"One"]);

        [popup release];
        [model release];

        // Only contentValues is bound (the content binding does not refill the popup), and the array is nil to
        // begin with
        Model *second = [[Model alloc] init];
        NSPopUpButton *valuesOnly = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 120, 25) pullsDown: NO];
        [valuesOnly bind: NSContentValuesBinding toObject: second withKeyPath: @"items.title" options: nil];
        settle();
        CHECK([joined(valuesOnly) isEqualToString: @""]);
        [second setItems: [NSArray arrayWithObjects: [Choice choiceWithTitle: @"A" value: @"a"],
                                                     [Choice choiceWithTitle: @"B" value: @"b"], nil]];
        settle();
        CHECK([joined(valuesOnly) isEqualToString: @"A,B"]);
        [(Choice *) [[second items] objectAtIndex: 0] setTitle: @"Z"];
        settle();
        CHECK([joined(valuesOnly) isEqualToString: @"Z,B"]);
        [[second mutableArrayValueForKey: @"items"] addObject: [Choice choiceWithTitle: @"C" value: @"c"]];
        settle();
        CHECK([joined(valuesOnly) isEqualToString: @"Z,B,C"]);
        [second setItems: nil];
        settle();
        CHECK([joined(valuesOnly) isEqualToString: @""]);
        [second setItems: [NSArray arrayWithObject: [Choice choiceWithTitle: @"D" value: @"d"]]];
        settle();
        CHECK([joined(valuesOnly) isEqualToString: @"D"]);
        // Unbinding leaves no observer on the model or its elements
        Choice *kept = [[[second items] objectAtIndex: 0] retain];
        [valuesOnly unbind: NSContentValuesBinding];
        CHECK([kept observationInfo] == nil);
        CHECK([second observationInfo] == nil);
        [kept release];
        [valuesOnly release];
        [second release];
    }

    if (failures)
        printf("FAIL: %d check(s) failed\n", failures);
    else
        printf("PASS\n");
    return failures ? 1 : 0;
}
