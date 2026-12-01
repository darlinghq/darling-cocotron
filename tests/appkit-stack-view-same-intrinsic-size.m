// An arranged view whose intrinsic size is invalidated and is the same when read again does not make the stack view
// arrange its views again, nor the window solve again. A playback control bar moves a scrubber and sets a clock
// label (another text of the same width) many times a second; with the controls in a stack view each of those changes
// asked the stack view for new constraints and a layout, and so had the constraints of the whole window solved
// (twice) per tick. A size that does change, also one that changes after the invalidation, is still arranged.
// So is one of a hidden view, which the stack view detaches.
//
// Solves are counted by the intrinsic size reads of a view nothing else touches.
//
// Build: clang -fobjc-arc -framework AppKit appkit-stack-view-same-intrinsic-size.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static long canaryReads;
static CGFloat externalWidth = 60;

@interface Canary : NSView
@end
@implementation Canary
- (NSSize)intrinsicContentSize { canaryReads++; return NSMakeSize(40, 18); }
@end

// A view whose size follows state that is not the view's own.
@interface ExternalSized : NSView
@end
@implementation ExternalSized
- (NSSize)intrinsicContentSize { return NSMakeSize(externalWidth, 18); }
@end

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil)
            [NSApp sendEvent:event];
    }
}

static NSTextField *label(NSString *text)
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [field setEditable:NO];
    [field setBezeled:NO];
    [field setDrawsBackground:NO];
    [field setStringValue:text];
    return field;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 500, 200)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered defer:NO];
        NSView *content = [window contentView];

        // A control bar placed by constraints: a scrubber, a clock, a view whose size is not its own, and a last label.
        NSSlider *scrubber = [[NSSlider alloc] initWithFrame:NSZeroRect];
        [scrubber setMinValue:0];
        [scrubber setMaxValue:100];
        NSTextField *clock = label(@"0:01");
        ExternalSized *external = [[ExternalSized alloc] initWithFrame:NSZeroRect];
        NSTextField *last = label(@"end");
        NSStackView *bar = [NSStackView stackViewWithViews:@[scrubber, clock, external, last]];
        [bar setSpacing:8];
        [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:bar];
        Canary *canary = [[Canary alloc] initWithFrame:NSZeroRect];
        [canary setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:canary];
        [[[bar leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:10] setActive:YES];
        [[[bar trailingAnchor] constraintEqualToAnchor:[content trailingAnchor] constant:-10] setActive:YES];
        [[[bar topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10] setActive:YES];
        [[[canary leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:10] setActive:YES];
        [[[canary topAnchor] constraintEqualToAnchor:[bar bottomAnchor] constant:10] setActive:YES];

        [window makeKeyAndOrderFront:nil];
        spin(0.5);

        // The texts below are the same width, as a clock's are.
        NSString *same[2] = {@"0:01", @"0:02"};
        [clock setStringValue:same[0]];
        NSSize narrow = [clock intrinsicContentSize];
        [clock setStringValue:same[1]];
        CHECK(NSEqualSizes(narrow, [clock intrinsicContentSize]));
        NSString *wide = @"10:01:01 of 12:00:00", *medium = @"10:01:01";
        [clock setStringValue:same[0]];
        spin(0.3);
        NSRect externalFrame = [external frame];
        CHECK(NSMinX([external frame]) >= NSMaxX([clock frame]) + 8 - 1);

        // 1. A scrubber moved and a clock set to a text of the same width, once per display cycle: nothing is solved.
        canaryReads = 0;
        for (int i = 1; i <= 30; i++) {
            [scrubber setDoubleValue:i];
            [clock setStringValue:same[i % 2]];
            spin(0.03);
        }
        fprintf(stderr, "30 same-size changes: canary reads %ld\n", canaryReads);
        CHECK(canaryReads == 0);
        CHECK(NSEqualRects([external frame], externalFrame));

        // 2. A text of another width is arranged: the views after the clock move by the difference.
        canaryReads = 0;
        [clock setStringValue:medium];
        spin(0.2);
        long perChange = canaryReads;
        CHECK(perChange >= 1);
        CHECK(fabs(NSWidth([clock frame]) - [clock intrinsicContentSize].width) < 1);
        CHECK(NSMinX([external frame]) >= NSMaxX([clock frame]) + 8 - 1);
        CHECK(NSMinX([external frame]) != NSMinX(externalFrame));
        canaryReads = 0;
        for (int i = 0; i < 6; i++) {
            [clock setStringValue:i % 2 ? medium : wide];
            spin(0.1);
            CHECK(fabs(NSWidth([clock frame]) - [clock intrinsicContentSize].width) < 1);
            CHECK(fabs(NSMinX([external frame]) - (NSMaxX([clock frame]) + 8)) < 2);
        }
        CHECK(canaryReads >= 6);

        // 3. A size that changes after the invalidation, before the display cycle, is the size that is arranged.
        spin(0.2);
        externalWidth = 60;
        [external invalidateIntrinsicContentSize];
        spin(0.2);
        externalWidth = 60;
        [external invalidateIntrinsicContentSize];
        externalWidth = 150;
        spin(0.2);
        CHECK(NSWidth([external frame]) == 150);
        CHECK(NSMinX([last frame]) >= NSMaxX([external frame]) + 8 - 1);

        // 4. A stack view that sets its views' frames (it and its views take no part in Auto Layout) does the same.
        NSWindow *plain = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 500, 100)
                                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                        backing:NSBackingStoreBuffered defer:NO];
        NSTextField *first = label(@"0:01");
        NSTextField *second = label(@"next");
        NSStackView *framed = [NSStackView stackViewWithViews:@[first, second]];
        [framed setSpacing:8];
        [framed setFrame:NSMakeRect(10, 10, 400, 30)];
        [[plain contentView] addSubview:framed];
        [plain makeKeyAndOrderFront:nil];
        spin(0.3);
        NSRect secondFrame = [second frame];
        CHECK(NSMinX(secondFrame) >= NSMaxX([first frame]) + 8 - 1);
        for (int i = 1; i <= 10; i++) {
            [first setStringValue:same[i % 2]];
            spin(0.03);
        }
        CHECK(NSEqualRects([second frame], secondFrame));
        [first setStringValue:wide];
        spin(0.2);
        CHECK(fabs(NSWidth([first frame]) - [first intrinsicContentSize].width) < 1);
        CHECK(NSMinX([second frame]) >= NSMaxX([first frame]) + 8 - 1);
        CHECK(NSMinX([second frame]) != NSMinX(secondFrame));

        // 5. Asking the stack view for its size between the change and the display cycle does not hide the change.
        [first setStringValue:same[0]];
        spin(0.2);
        NSRect before = [second frame];
        [first setStringValue:wide];
        (void) [framed fittingSize];
        (void) [framed intrinsicContentSize];
        spin(0.2);
        CHECK(NSMinX([second frame]) != NSMinX(before));
        CHECK(NSMinX([second frame]) >= NSMaxX([first frame]) + 8 - 1);

        // 6. Stack views in stack views, laid out directly: the outer one is arranged after the inner one changed its size.
        NSTextField *a = label(@"0:01"), *b = label(@"b"), *c = label(@"c");
        NSStackView *inner = [NSStackView stackViewWithViews:@[a, b]];
        NSStackView *middle = [NSStackView stackViewWithViews:@[inner, c]];
        NSStackView *outer = [NSStackView stackViewWithViews:@[middle, label(@"d")]];
        [outer setFrame:NSMakeRect(10, 50, 480, 30)];
        [[plain contentView] addSubview:outer];
        [outer layoutSubtreeIfNeeded];
        spin(0.2);
        NSTextField *d = [[outer views] lastObject];
        NSRect dBefore = [outer convertRect:[d frame] fromView:[d superview]];
        [a setStringValue:wide];
        [outer layoutSubtreeIfNeeded];
        spin(0.2);
        NSRect dAfter = [outer convertRect:[d frame] fromView:[d superview]];
        CHECK(NSMinX(dAfter) > NSMinX(dBefore));

        // 7. A hidden (so detached) arranged view that is invalidated and answers the size it had does not make the
        // stack view arrange again either; one that answers another size does, when it is shown.
        NSTextField *hiddenClock = label(@"0:01");
        [bar setDetachesHiddenViews:YES];
        [bar addArrangedSubview:hiddenClock];
        [hiddenClock setHidden:YES];
        spin(0.3);
        CHECK([[bar detachedViews] containsObject:hiddenClock]);
        canaryReads = 0;
        for (int i = 1; i <= 30; i++) {
            [hiddenClock setStringValue:same[i % 2]];
            spin(0.03);
        }
        fprintf(stderr, "30 same-size changes of a hidden arranged view: canary reads %ld\n", canaryReads);
        CHECK(canaryReads == 0);
        [hiddenClock setStringValue:wide];
        [hiddenClock setHidden:NO];
        spin(0.3);
        CHECK(fabs(NSWidth([hiddenClock frame]) - [hiddenClock intrinsicContentSize].width) < 1);
        CHECK(NSMinX([hiddenClock frame]) >= NSMaxX([last frame]) + 8 - 1);

        [plain orderOut:nil];
        [window orderOut:nil];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
