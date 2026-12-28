// Copyright (C) 2026 Darling contributors
//
// Adding, moving or removing one subview of a layer-backed view with many of them reads the arrays of views and layers a
// bounded number of times per subview; it does not search for the layer of each. The order of the layers is covered by
// appkit-subview-layer-order.m, appkit-late-layer-sublayer-order.m and appkit-subview-remove-resorts-sublayers.m.
// Shows no window. Usage: appkit-subview-change-cost. Prints a line per check, then PASS or FAIL.
#import <AppKit/AppKit.h>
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
static void expectReads(const char *what, BOOL otherLayer) {
    BOOL ok = reads <= (unsigned long) kSiblings * kReadsPerSibling;
    printf("%s: %s%s: %lu array reads with %d siblings\n", ok ? "ok" : "FAIL", what,
           otherLayer ? ", with a layer of no view" : "", reads, kSiblings);
    if (!ok)
        failures++;
    reads = 0;
}

static NSView *layerBackedView(void) {
    NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [view setWantsLayer: YES];
    return view;
}

int main(void) {
    @autoreleasepool {
        Method method = class_getInstanceMethod(object_getClass([NSMutableArray array]), @selector(objectAtIndex:));

        for (int otherLayer = 0; otherLayer < 2; otherLayer++) {
            NSView *parent = layerBackedView(), *added = layerBackedView();
            if (otherLayer)
                [[parent layer] addSublayer: [CALayer layer]];
            for (int i = 0; i < kSiblings; i++)
                [parent addSubview: layerBackedView()];
            NSView *middle = [[parent subviews] objectAtIndex: kSiblings / 2];

            original = method_setImplementation(method, (IMP) countingObjectAtIndex);
            reads = 0;
            [parent addSubview: added];
            expectReads("add one at the end", otherLayer);
            [parent addSubview: added positioned: NSWindowBelow relativeTo: middle];
            expectReads("move it to the middle", otherLayer);
            [added removeFromSuperview];
            expectReads("remove it", otherLayer);
            [parent addSubview: added positioned: NSWindowBelow relativeTo: nil];
            expectReads("add one at the start", otherLayer);
            method_setImplementation(method, original);
        }
    }
    printf("%s\n", failures == 0 ? "PASS" : "FAIL");
    return failures != 0;
}
