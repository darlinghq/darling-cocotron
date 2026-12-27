// Copyright (C) 2026 Darling contributors
//
// The selection of an NSArrayController holds only indexes that have an arranged object. The setters leave out the others,
// so NSNotFound clears the selection, also when the controller avoids an empty selection (its default). Indexes are 64 bits
// wide in a 64-bit program. The methods that take one are called with the types of the public SDK.
// Needs no display. Passes on macOS 26.7.3.
// Build: clang -framework Foundation -framework AppKit appkit-arraycontroller-selection-range.m (no ARC)
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

static NSArrayController *makeController(BOOL avoidsEmptySelection) {
    NSArrayController *controller = [[[NSArrayController alloc]
        initWithContent: [NSMutableArray arrayWithObjects: @"a", @"b", @"c", nil]] autorelease];
    [controller setAvoidsEmptySelection: avoidsEmptySelection];
    [controller setSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]];
    return controller;
}

static NSIndexSet *indexes(NSUInteger first, NSUInteger second) {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSetWithIndex: first];
    [set addIndex: second];
    return set;
}

static BOOL setIndex(NSArrayController *controller, NSUInteger index) {
    return ((BOOL (*)(id, SEL, NSUInteger)) objc_msgSend)(controller, @selector(setSelectionIndex:), index);
}

static void checkSelection(NSArrayController *controller, NSString *expected, const char *what) {
    NSString *selected = [[controller selectedObjects] componentsJoinedByString: @","];
    NSUInteger index = [expected length] ? [@"abc" rangeOfString: [expected substringToIndex: 1]].location : NSNotFound;
    CHECK([selected isEqualToString: expected] && [controller selectionIndex] == index &&
              [[controller selectionIndexes] count] == [[controller selectedObjects] count],
          "%s: selected \"%s\", index %lu", what, [selected UTF8String], (unsigned long) [controller selectionIndex]);
}

// Runs the statements and reports an exception as a failure.
#define CHECK_SELECTION(controller, statement, expected, what) do { \
    @try { statement; checkSelection(controller, expected, what); } \
    @catch (NSException *exception) { CHECK(0, "%s: %s", what, [[exception reason] UTF8String]); } \
} while (0)

static BOOL raises(NSArrayController *controller, SEL selector, id object, NSUInteger index) {
    @try {
        if (object != nil)
            ((void (*)(id, SEL, id, NSUInteger)) objc_msgSend)(controller, selector, object, index);
        else
            ((void (*)(id, SEL, NSUInteger)) objc_msgSend)(controller, selector, index);
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: NSRangeException];
    }
    return NO;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    for (int avoids = 0; avoids < 2; avoids++) {
        printf("%s\n", avoids ? "avoids an empty selection" : "allows an empty selection");
        NSArrayController *c = makeController(avoids);
        CHECK_SELECTION(c, setIndex(c, 2), @"c", "setSelectionIndex: 2");
        BOOL answer = NO;
        CHECK_SELECTION(c, answer = setIndex(c, NSNotFound), @"", "setSelectionIndex: NSNotFound");
        CHECK(answer, "setSelectionIndex: NSNotFound answers YES");
        c = makeController(avoids);
        CHECK_SELECTION(c, setIndex(c, 3), @"", "setSelectionIndex: past the end");
#if __LP64__
        c = makeController(avoids);
        CHECK_SELECTION(c, setIndex(c, 0x100000001), @"", "setSelectionIndex: 2^32 + 1");
#endif
        c = makeController(avoids);
        CHECK_SELECTION(c, [c setSelectionIndexes: [NSIndexSet indexSet]], @"", "setSelectionIndexes: none");
        c = makeController(avoids);
        CHECK_SELECTION(c, [c setSelectionIndexes: indexes(2, 5)], @"c", "setSelectionIndexes: 2 and 5");
        c = makeController(avoids);
        CHECK_SELECTION(c, [c setSelectionIndexes: indexes(3, 5)], @"", "setSelectionIndexes: 3 and 5");
        c = makeController(avoids);
        CHECK_SELECTION(c, [c addSelectionIndexes: indexes(2, 5)], @"b,c", "addSelectionIndexes: 2 and 5");
        c = makeController(avoids);
        CHECK_SELECTION(c, [c addSelectionIndexes: indexes(3, 5)], @"b", "addSelectionIndexes: 3 and 5");
        c = makeController(avoids);
        CHECK_SELECTION(c, [c removeSelectionIndexes: [NSIndexSet indexSetWithIndex: 1]], @"", "removeSelectionIndexes: 1");
        // The controller still selects something itself when its objects change.
        c = makeController(avoids);
        [c removeObjectAtArrangedObjectIndex: 1];
        CHECK([[c selectedObjects] count] == (NSUInteger) avoids, "removing the selected object leaves %lu selected",
              (unsigned long) [[c selectedObjects] count]);
    }

    SEL insert = @selector(insertObject:atArrangedObjectIndex:), removal = @selector(removeObjectAtArrangedObjectIndex:);
    CHECK(raises(makeController(YES), insert, @"x", 4), "insertObject:atArrangedObjectIndex: 4 raises");
    CHECK(raises(makeController(YES), removal, nil, 3), "removeObjectAtArrangedObjectIndex: 3 raises");
#if __LP64__
    CHECK(raises(makeController(YES), insert, @"x", 0x100000001), "insertObject:atArrangedObjectIndex: 2^32 + 1 raises");
    CHECK(raises(makeController(YES), removal, nil, 0x100000001), "removeObjectAtArrangedObjectIndex: 2^32 + 1 raises");
#endif

    printf("%d failure(s)\n", failures);
    [pool drain];
    return failures != 0;
}
