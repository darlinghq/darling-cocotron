// Copyright (C) 2026 Darling contributors
//
// One change of the sublayers of a layer with many of them reads the arrays a bounded number of times per sublayer; it
// does not search for each of them. Also: which layers have the layer as their superlayer after a change.
// Needs no window server. Usage: quartzcore-sublayer-change-cost. Prints a line per check, then PASS or FAIL.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdio.h>

enum { kSiblings = 400, kReadsPerSibling = 20 };

static unsigned long reads;
static IMP original;
static id countingObjectAtIndex(id self, SEL _cmd, NSUInteger index) {
    reads++;
    return ((id (*)(id, SEL, NSUInteger)) original)(self, _cmd, index);
}

static int failures;
static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", what);
    if (!ok)
        failures++;
}
static void expectReads(const char *what) {
    printf("%s: %lu array reads with %d siblings\n", what, reads, kSiblings);
    expect(reads <= (unsigned long) kSiblings * kReadsPerSibling, what);
    reads = 0;
}

int main(void) {
    @autoreleasepool {
        CALayer *parent = [CALayer layer], *other = [CALayer layer];
        NSMutableArray *layers = [NSMutableArray array];
        for (int i = 0; i < kSiblings; i++)
            [layers addObject: [CALayer layer]];
        CALayer *first = [layers objectAtIndex: 0], *middle = [layers objectAtIndex: kSiblings / 2],
                *last = [layers lastObject];
        NSArray *reversed = [[layers reverseObjectEnumerator] allObjects];
        [parent setSublayers: layers];

        Method method = class_getInstanceMethod(object_getClass(layers), @selector(objectAtIndex:));
        original = method_setImplementation(method, (IMP) countingObjectAtIndex);
        reads = 0;

        CALayer *added = [CALayer layer];
        [parent addSublayer: added];
        expectReads("add one at the end");
        [added removeFromSuperlayer];
        expectReads("remove the last one");
        [middle removeFromSuperlayer];
        expectReads("remove one in the middle");
        [parent insertSublayer: middle atIndex: kSiblings / 2];
        expectReads("insert one in the middle");
        [parent insertSublayer: last atIndex: 0];
        expectReads("move the last one to the front");
        [parent replaceSublayer: middle with: added];
        expectReads("replace one");
        [parent setSublayers: reversed];
        expectReads("reverse all");
        [parent setSublayers: nil];
        expectReads("remove all");

        method_setImplementation(method, original);

        [other addSublayer: last];
        [parent setSublayers: [NSArray arrayWithObjects: first, middle, nil]];
        [parent setSublayers: [NSArray arrayWithObjects: last, middle, added, nil]];
        expect([[parent sublayers] isEqualToArray: ([NSArray arrayWithObjects: last, middle, added, nil])],
               "the sublayers are the new ones, in their order");
        expect([first superlayer] == nil, "one that is not kept has no superlayer");
        expect([middle superlayer] == parent, "one that is kept has its superlayer");
        expect([added superlayer] == parent, "a new one has the layer as its superlayer");
        expect([last superlayer] == parent && [[other sublayers] count] == 0,
               "one from another layer has left that");
    }
    printf("%s\n", failures == 0 ? "PASS" : "FAIL");
    return failures != 0;
}
