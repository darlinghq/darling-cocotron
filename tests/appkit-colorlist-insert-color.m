// Copyright (C) 2026 Darling contributors
//
// -[NSColorList insertColor:key:atIndex:] puts a key into the list once: one that is there already moves to the index. An
// index past the end raises, also one that does not fit 32 bits. The method is called with the types of the public SDK.
// Needs no display. Passes on macOS 26.7.3.
// Build: clang -framework Foundation -framework AppKit appkit-colorlist-insert-color.m (no ARC)
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

static NSColorList *makeList(void) {
    NSColorList *list = [[[NSColorList alloc] initWithName: @"appkit-colorlist-insert-color"] autorelease];
    [list setColor: [NSColor redColor] forKey: @"a"];
    [list setColor: [NSColor greenColor] forKey: @"b"];
    [list setColor: [NSColor yellowColor] forKey: @"c"];
    return list;
}

static void insert(NSColorList *list, NSString *key, NSUInteger index) {
    ((void (*)(id, SEL, id, id, NSUInteger)) objc_msgSend)(list, @selector(insertColor:key:atIndex:), [NSColor blueColor],
                                                           key, index);
}

static void expect(NSString *key, NSUInteger index, NSString *expected) {
    NSColorList *list = makeList();
    insert(list, key, index);
    NSString *keys = [[list allKeys] componentsJoinedByString: @","];
    BOOL others = YES;
    for (NSString *other in [NSArray arrayWithObjects: @"a", @"b", @"c", nil]) {
        NSUInteger position = [[makeList() allKeys] indexOfObject: other];
        NSColor *color = position == 0 ? [NSColor redColor] : position == 1 ? [NSColor greenColor] : [NSColor yellowColor];
        if (![other isEqualToString: key] && ![[list colorWithKey: other] isEqual: color])
            others = NO;
    }
    CHECK([keys isEqualToString: expected] && others && [[list colorWithKey: key] isEqual: [NSColor blueColor]],
          "\"%s\" at %lu gives %s, expected %s", [key UTF8String], (unsigned long) index, [keys UTF8String],
          [expected UTF8String]);
}

static BOOL raises(NSUInteger index) {
    @try {
        insert(makeList(), @"x", index);
    } @catch (NSException *exception) {
        return [[exception name] isEqualToString: NSRangeException];
    }
    return NO;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    expect(@"x", 0, @"x,a,b,c");
    expect(@"x", 1, @"a,x,b,c");
    expect(@"x", 3, @"a,b,c,x");

    expect(@"a", 0, @"a,b,c");
    expect(@"a", 1, @"a,b,c");
    expect(@"a", 2, @"b,a,c");
    expect(@"a", 3, @"b,c,a");
    expect(@"b", 0, @"b,a,c");
    expect(@"c", 0, @"c,a,b");
    expect(@"c", 1, @"a,c,b");
    expect(@"c", 2, @"a,b,c");

    CHECK(raises(4), "an index past the end raises");
    CHECK(raises(NSNotFound), "NSNotFound raises");
#if __LP64__
    CHECK(raises(0x100000000), "an index of 2^32 raises");
#endif

    printf("%d failure(s)\n", failures);
    [pool drain];
    return failures != 0;
}
