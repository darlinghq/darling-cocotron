// Copyright (C) 2026 Lubos Dolezel
//
// The arranged objects of NSTreeController and NSArrayController inside a key-value observing
// callback for the controller's "content":
//  - they already hold the new content, whether or not they were read before the change;
//  - the callback is called once per change;
//  - GUESS: after a second change (non-empty to a different non-empty content) they hold the
//    second content; probe P32 changed each controller once, so this is an extrapolation;
//  - setting the same content object again after an in-place change (probe P34) arranges it inside one
//    "content" callback, for a tree controller and for an array controller's own content; a nil
//    content set after nil posts nothing.
// Black-box observation: macOS 26.1 (arm64), probe P32: the tree controller's arrangedObjects
// childNodes count 1 and the array controller's arrangedObjects count 2 inside the callback and
// after it, in all four cases of reading or not reading them first, one callback per change.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); failures++; } } while (0)

// Records the arranged count seen by each "content" callback
@interface ContentObserver : NSObject {
@public
    int calls;
    NSInteger arrangedInside;
}
@end

@implementation ContentObserver
- (void) observeValueForKeyPath: (NSString *) keyPath ofObject: (id) object change: (NSDictionary *) change context: (void *) context {
    calls++;
    if ([object isKindOfClass: [NSTreeController class]])
        arrangedInside = [[[object arrangedObjects] childNodes] count];
    else
        arrangedInside = [[object arrangedObjects] count];
}
@end

static NSMutableDictionary *item(NSString *name) {
    return [NSMutableDictionary dictionaryWithObjectsAndKeys: name, @"name", [NSMutableArray array], @"children", nil];
}

static NSMutableArray *items(NSUInteger count) {
    NSMutableArray *array = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++)
        [array addObject: item([NSString stringWithFormat: @"i%lu", (unsigned long) i])];
    return array;
}

static NSInteger arrangedCount(id controller) {
    if ([controller isKindOfClass: [NSTreeController class]])
        return [[[controller arrangedObjects] childNodes] count];
    return [[controller arrangedObjects] count];
}

static id newController(BOOL tree) {
    id controller = tree ? [[NSTreeController alloc] init] : [[NSArrayController alloc] init];
    if (tree)
        [controller setChildrenKeyPath: @"children"];
    [controller setContent: [NSMutableArray array]];
    return controller;
}

// Sets content of newCount items on a controller that held none, observing "content" with new and old values
static void checkFirstChange(BOOL tree, BOOL readFirst, NSUInteger newCount) {
    id controller = newController(tree);
    if (readFirst)
        CHECK(arrangedCount(controller) == 0);
    ContentObserver *observer = [[ContentObserver alloc] init];
    [controller addObserver: observer forKeyPath: @"content"
                    options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld context: NULL];
    [controller setContent: items(newCount)];
    [controller removeObserver: observer forKeyPath: @"content"];

    CHECK(observer->calls == 1);
    CHECK(observer->arrangedInside == (NSInteger) newCount);
    CHECK(arrangedCount(controller) == (NSInteger) newCount);
    [observer release];
    [controller release];
}

// GUESS: changes non-empty content to a different non-empty content and the callback sees the second one (probe P32
// changed each controller once)
static void checkSecondChange(BOOL tree) {
    id controller = newController(tree);
    [controller setContent: items(2)];
    CHECK(arrangedCount(controller) == 2);
    ContentObserver *observer = [[ContentObserver alloc] init];
    [controller addObserver: observer forKeyPath: @"content"
                    options: NSKeyValueObservingOptionNew | NSKeyValueObservingOptionOld context: NULL];
    [controller setContent: items(3)];
    CHECK(observer->calls == 1);
    CHECK(observer->arrangedInside == 3);
    [controller setContent: items(1)];
    CHECK(observer->calls == 2);
    CHECK(observer->arrangedInside == 1);
    [controller removeObserver: observer forKeyPath: @"content"];
    [observer release];
    [controller release];
}

// Probe P34 (macOS 26.1): setting the same content again.
// Tree: created with content and given a children key path it arranges the content; an in-place add alone does not
// rearrange; setContent: with the same array arranges again inside one "content" callback.
// Array: after an in-place add to the object -content returned, setContent: with that object arranges it inside one
// "content" callback; nil set after nil posts nothing.
static void checkSameContent(void) {
    NSMutableArray *content = items(2);
    NSTreeController *tree = [[NSTreeController alloc] initWithContent: content];
    [tree setChildrenKeyPath: @"children"];
    CHECK(arrangedCount(tree) == 2);
    CHECK([tree content] == content);
    ContentObserver *observer = [[ContentObserver alloc] init];
    [tree addObserver: observer forKeyPath: @"content" options: 0 context: NULL];
    [content addObject: item(@"added")];
    CHECK(arrangedCount(tree) == 2);
    [tree setContent: content];
    CHECK(arrangedCount(tree) == 3);
    CHECK(observer->calls == 1);
    CHECK(observer->arrangedInside == 3);
    [tree removeObserver: observer forKeyPath: @"content"];
    [observer release];
    [tree release];

    NSArrayController *array = [[NSArrayController alloc] init];
    [array setContent: items(2)];
    CHECK(arrangedCount(array) == 2);
    NSMutableArray *held = [array content];
    observer = [[ContentObserver alloc] init];
    [array addObserver: observer forKeyPath: @"content" options: 0 context: NULL];
    [held addObject: item(@"added")];
    [array setContent: held];
    CHECK(arrangedCount(array) == 3);
    CHECK(observer->calls == 1);
    CHECK(observer->arrangedInside == 3);
    [array removeObserver: observer forKeyPath: @"content"];
    [observer release];

    [array setContent: nil];
    observer = [[ContentObserver alloc] init];
    [array addObserver: observer forKeyPath: @"content" options: 0 context: NULL];
    [array setContent: nil];
    CHECK(arrangedCount(array) == 0);
    CHECK(observer->calls == 0);
    [array removeObserver: observer forKeyPath: @"content"];
    [observer release];
    [array release];
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        // Probe P32 cases 1 and 2: tree, one new item, arranged objects read before or not
        checkFirstChange(YES, YES, 1);
        checkFirstChange(YES, NO, 1);
        // Cases 3 and 4: array, two new items
        checkFirstChange(NO, YES, 2);
        checkFirstChange(NO, NO, 2);
        checkSecondChange(YES);
        checkSecondChange(NO);
        checkSameContent();
    }

    if (failures)
        printf("FAIL: %d check(s) failed\n", failures);
    else
        printf("PASS\n");
    return failures ? 1 : 0;
}
