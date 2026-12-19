/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// Benchmark and regression test for over-invalidation of layer-backed views (darlinghq/darling#3462).
// A window holds about 200 layer-backed leaf views in nested pane/stack containers, every view counting its
// -drawRect: calls. It measures, with mach_absolute_time, the cost of
//   (a) a full display,
//   (b) the display after -setNeedsDisplay: on one leaf,
//   (c) the display after -setNeedsDisplayInRect: with a small rect of that leaf,
//   (d) the display after -setNeedsDisplay: on a window-sized container,
// and how many views drew in each. (b) and (c) FAIL when more than the one invalidated view draws. (d) only reports.
// Cases that isolate the fixed cost of a display pass (they only report):
//   (e) displayIfNeeded with nothing dirty, on the window and on the content view,
//   (f) the hierarchy of (a) and (b) built without wantsLayer,
//   (g) -displayIfNeeded called on the dirty leaf itself, not on the window,
//   (h) (a) and (b) with 50 and with 400 leaves, to see whether the fixed cost grows with the layer count.
// Case that FAILS when an unlayered view's invalidation stops at a layer-backed ancestor:
//   (j) a view without a layer inside a layer-backed container draws into the window's backing store, so
//       its invalidation must redraw the ancestors behind it, not only the container.
// Usage: appkit-layer-draw-cost. Prints the numbers, then PASS/FAIL.
#import <AppKit/AppKit.h>
#include <mach/mach_time.h>
#include <stdio.h>

enum { kPanes = 4, kStacksPerPane = 5, kLeavesPerStack = 10, kLeafCount = kPanes * kStacksPerPane * kLeavesPerStack };

static int leafDraws, containerDraws, plainDraws;

@interface LeafView : NSView
@end
@implementation LeafView
- (void) drawRect: (NSRect) rect {
    leafDraws++;
    [[NSColor colorWithCalibratedWhite: 0.9 alpha: 1] set];
    NSRectFill(rect);
}
@end

@interface ContainerView : NSView
@end
@implementation ContainerView
- (void) drawRect: (NSRect) rect {
    containerDraws++;
}
@end

// A view that cannot have a backing layer, so it draws into the window backing store.
@interface PlainView : NSView
@end
@implementation PlainView
- (CALayer *) makeBackingLayer {
    return nil;
}
- (void) drawRect: (NSRect) rect {
    plainDraws++;
}
@end

static double toMillis(uint64_t ticks) {
    static mach_timebase_info_data_t base;
    if (base.denom == 0)
        mach_timebase_info(&base);
    return (double) ticks * base.numer / base.denom / 1e6;
}

static void pump(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event)
            [NSApp sendEvent: event];
    }
}

// Runs the display of the invalidation done by `invalidate` and returns its time in milliseconds.
static double timedDisplay(NSWindow *window, void (^invalidate)(void), int *leaves, int *containers) {
    leafDraws = containerDraws = 0;
    invalidate();
    uint64_t start = mach_absolute_time();
    [window displayIfNeeded];
    uint64_t end = mach_absolute_time();
    *leaves = leafDraws;
    *containers = containerDraws;
    return toMillis(end - start);
}

static NSView *makeContainer(NSRect frame) {
    NSView *view = [[[ContainerView alloc] initWithFrame: frame] autorelease];
    [view setWantsLayer: YES];
    return view;
}

// Cases (e) to (h): the same kind of hierarchy with a chosen shape, with or without layers.
static NSWindow *buildWindow(BOOL layers, int panes, int stacksPerPane, int leavesPerStack, NSView **contentOut, NSView **sampleOut) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 800, 600)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSView *content = [[[ContainerView alloc] initWithFrame: NSMakeRect(0, 0, 800, 600)] autorelease];
    [content setWantsLayer: layers];
    int total = panes * stacksPerPane * leavesPerStack, index = 0;
    CGFloat paneWidth = 800.0 / panes, stackHeight = 600.0 / stacksPerPane, leafWidth = paneWidth / leavesPerStack;
    for (int p = 0; p < panes; p++) {
        NSView *pane = [[[ContainerView alloc] initWithFrame: NSMakeRect(p * paneWidth, 0, paneWidth, 600)] autorelease];
        [pane setWantsLayer: layers];
        [content addSubview: pane];
        for (int s = 0; s < stacksPerPane; s++) {
            NSView *stack = [[[ContainerView alloc] initWithFrame: NSMakeRect(0, s * stackHeight, paneWidth, stackHeight)] autorelease];
            [stack setWantsLayer: layers];
            [pane addSubview: stack];
            for (int l = 0; l < leavesPerStack; l++) {
                NSView *leaf = [[[LeafView alloc] initWithFrame: NSMakeRect(l * leafWidth, 0, leafWidth, stackHeight)] autorelease];
                [leaf setWantsLayer: layers];
                [stack addSubview: leaf];
                if (index++ == total / 3)
                    *sampleOut = leaf;
            }
        }
    }
    [window setContentView: content];
    [window orderFront: nil];
    pump(1.5);
    *contentOut = content;
    return window;
}

// Prints (a) and (b) for a hierarchy built by buildWindow.
static void reportFullAndOne(const char *label, NSWindow *window, NSView *content, NSView *sample, int leafCount) {
    int leaves, containers;
    timedDisplay(window, ^{}, &leaves, &containers);
    double full = timedDisplay(window, ^{ [content setNeedsDisplay: YES]; }, &leaves, &containers);
    printf("%s (a) full display of %d leaf views: %.2f ms, %d leaf draws, %d container draws\n",
           label, leafCount, full, leaves, containers);
    double one = timedDisplay(window, ^{ [sample setNeedsDisplay: YES]; }, &leaves, &containers);
    printf("%s (b) setNeedsDisplay: on one leaf: %.2f ms, %d leaf draws, %d container draws\n", label, one, leaves, containers);
}

int main(int argc, char **argv) {
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect contentRect = NSMakeRect(0, 0, 800, 600);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 800, 600)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *content = makeContainer(contentRect);
        NSView *sampleLeaf = nil;
        NSInteger leafIndex = 0;
        for (int p = 0; p < kPanes; p++) {
            NSView *pane = makeContainer(NSMakeRect(p * 200, 0, 200, 600));
            [content addSubview: pane];
            for (int s = 0; s < kStacksPerPane; s++) {
                NSView *stack = makeContainer(NSMakeRect(0, s * 120, 200, 120));
                [pane addSubview: stack];
                for (int l = 0; l < kLeavesPerStack; l++) {
                    NSView *leaf = [[[LeafView alloc] initWithFrame: NSMakeRect(l * 20, 0, 20, 120)] autorelease];
                    [leaf setWantsLayer: YES];
                    [stack addSubview: leaf];
                    if (leafIndex++ == kLeafCount / 3)
                        sampleLeaf = leaf;
                }
            }
        }
        [window setContentView: content];
        [window orderFront: nil];
        pump(1.5);

        int leaves, containers;
        // Drain whatever the mapping left dirty so the measurements start from a clean window.
        timedDisplay(window, ^{}, &leaves, &containers);

        double full = timedDisplay(window, ^{ [content setNeedsDisplay: YES]; }, &leaves, &containers);
        printf("(a) full display of %d leaf views: %.2f ms, %d leaf draws, %d container draws\n",
               kLeafCount, full, leaves, containers);

        double one = timedDisplay(window, ^{ [sampleLeaf setNeedsDisplay: YES]; }, &leaves, &containers);
        printf("(b) setNeedsDisplay: on one leaf: %.2f ms, %d leaf draws, %d container draws\n", one, leaves, containers);
        if (leaves == 0) {
            printf("FAIL (b) the invalidated leaf did not draw\n");
            failures++;
        } else if (leaves + containers > 1) {
            printf("FAIL (b) %d views drew, expected 1\n", leaves + containers);
            failures++;
        }

        NSRect small = NSMakeRect(2, 2, 6, 6);
        double part = timedDisplay(window, ^{ [sampleLeaf setNeedsDisplayInRect: small]; }, &leaves, &containers);
        printf("(c) setNeedsDisplayInRect: on one leaf: %.2f ms, %d leaf draws, %d container draws\n", part, leaves, containers);
        if (leaves == 0) {
            printf("FAIL (c) the invalidated leaf did not draw\n");
            failures++;
        } else if (leaves + containers > 1) {
            printf("FAIL (c) %d views drew, expected 1\n", leaves + containers);
            failures++;
        }

        double whole = timedDisplay(window, ^{ [content setNeedsDisplay: YES]; }, &leaves, &containers);
        printf("(d) setNeedsDisplay: on the window-sized container: %.2f ms, %d leaf draws of %d, %d container draws of %d\n",
               whole, leaves, kLeafCount, containers, 1 + kPanes + kPanes * kStacksPerPane);

        // (e) nothing dirty: the window returns at once, the content view walks its subviews.
        timedDisplay(window, ^{}, &leaves, &containers);
        double clean = timedDisplay(window, ^{}, &leaves, &containers);
        printf("(e) window displayIfNeeded with nothing dirty: %.2f ms, %d leaf draws, %d container draws\n", clean, leaves, containers);
        leafDraws = containerDraws = 0;
        uint64_t cleanStart = mach_absolute_time();
        [content displayIfNeeded];
        double cleanWalk = toMillis(mach_absolute_time() - cleanStart);
        printf("(e) content view displayIfNeeded with nothing dirty: %.2f ms, %d leaf draws, %d container draws\n",
               cleanWalk, leafDraws, containerDraws);

        // (g) the dirty leaf displays itself: no window displayIfNeeded, no window flush of its own.
        leafDraws = containerDraws = 0;
        [sampleLeaf setNeedsDisplay: YES];
        uint64_t directStart = mach_absolute_time();
        [sampleLeaf displayIfNeeded];
        double direct = toMillis(mach_absolute_time() - directStart);
        printf("(g) [leaf displayIfNeeded] on the dirty leaf: %.2f ms, %d leaf draws, %d container draws\n",
               direct, leafDraws, containerDraws);
        timedDisplay(window, ^{}, &leaves, &containers);

        // (j) a view without a layer draws into the window backing, so more than its container redraws.
        {
            NSView *stack = [sampleLeaf superview];
            PlainView *plain = [[[PlainView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
            [stack addSubview: plain];
            timedDisplay(window, ^{}, &leaves, &containers);
            plainDraws = 0;
            timedDisplay(window, ^{ [plain setNeedsDisplay: YES]; }, &leaves, &containers);
            printf("(j) setNeedsDisplay: on a view without a layer: %d plain draws, %d container draws\n", plainDraws, containers);
            if (plain.layer != nil) {
                printf("FAIL (j) the view got a layer, so the case does not test what it should\n");
                failures++;
            } else if (plainDraws == 0 || containers < 2) {
                printf("FAIL (j) the view without a layer drew %d times with %d containers, expected its ancestors to redraw\n", plainDraws, containers);
                failures++;
            }
            [plain removeFromSuperview];
        }
        [window orderOut: nil];

        // (f) the same hierarchy without layers.
        {
            NSView *plainContent = nil, *plainLeaf = nil;
            NSWindow *plain = buildWindow(NO, kPanes, kStacksPerPane, kLeavesPerStack, &plainContent, &plainLeaf);
            reportFullAndOne("(f) wantsLayer NO", plain, plainContent, plainLeaf, kLeafCount);
            [plain orderOut: nil];
        }

        // (h) the layer-backed hierarchy with 50 and with 400 leaves.
        {
            NSView *smallContent = nil, *smallLeaf = nil;
            NSWindow *small50 = buildWindow(YES, 5, 5, 2, &smallContent, &smallLeaf);
            reportFullAndOne("(h) 50 leaves", small50, smallContent, smallLeaf, 50);
            [small50 orderOut: nil];
            NSView *bigContent = nil, *bigLeaf = nil;
            NSWindow *big400 = buildWindow(YES, kPanes, kStacksPerPane, 20, &bigContent, &bigLeaf);
            reportFullAndOne("(h) 400 leaves", big400, bigContent, bigLeaf, 400);
            [big400 orderOut: nil];
        }
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
