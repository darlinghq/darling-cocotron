// An intrinsic size that was invalidated and is the same when read again does not have the constraints of the
// window solved again. A playback control bar moves a scrubber and sets a clock label (another text of the same width)
// many times a second; every one of those called -invalidateIntrinsicContentSize, and each display cycle then
// solved the whole window twice (the fit of the window and the layout), 1.4 to 2.3 s each in a Debug build,
// so the main thread did nothing else.
//
// Solves are counted by the intrinsic size reads of a view nothing else touches: the solver reads the intrinsic
// size of every view of the window when it builds a pass.
//
// Build: clang -fobjc-arc -framework AppKit appkit-window-fit-skips-same-intrinsic-size.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static long canaryReads;
static CGFloat externalWidth = 60;
static long probeConstraintUpdates;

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
- (void)updateConstraints { probeConstraintUpdates++; [super updateConstraints]; }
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

static NSView *place(NSView *view, NSView *content)
{
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [content addSubview:view];
    return view;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 200)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered defer:NO];
        NSView *content = [window contentView];

        NSSlider *scrubber = [[NSSlider alloc] initWithFrame:NSZeroRect];
        [scrubber setMinValue:0];
        [scrubber setMaxValue:100];
        place(scrubber, content);
        NSTextField *clock = [[NSTextField alloc] initWithFrame:NSZeroRect];
        [clock setEditable:NO];
        [clock setBezeled:NO];
        [clock setDrawsBackground:NO];
        [clock setStringValue:@"0:01"];
        place(clock, content);
        Canary *canary = [[Canary alloc] initWithFrame:NSZeroRect];
        place(canary, content);
        ExternalSized *external = [[ExternalSized alloc] initWithFrame:NSZeroRect];
        place(external, content);

        [[[scrubber leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:20] setActive:YES];
        [[[scrubber trailingAnchor] constraintEqualToAnchor:[content trailingAnchor] constant:-20] setActive:YES];
        [[[scrubber topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10] setActive:YES];
        [[[clock leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:20] setActive:YES];
        [[[clock topAnchor] constraintEqualToAnchor:[scrubber bottomAnchor] constant:8] setActive:YES];
        // the clock is as wide as its text, and the window as wide as the clock needs
        [[[clock trailingAnchor] constraintLessThanOrEqualToAnchor:[content trailingAnchor] constant:-20] setActive:YES];
        [[[canary leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:20] setActive:YES];
        [[[canary topAnchor] constraintEqualToAnchor:[clock bottomAnchor] constant:8] setActive:YES];
        [[[external leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:20] setActive:YES];
        [[[external topAnchor] constraintEqualToAnchor:[canary bottomAnchor] constant:8] setActive:YES];

        [window makeKeyAndOrderFront:nil];
        spin(0.5);

        // The two texts below are the same width, as a clock's are.
        NSString *same[2] = {@"0:01", @"0:02"};
        [clock setStringValue:same[0]];
        NSSize narrow = [clock intrinsicContentSize];
        [clock setStringValue:same[1]];
        CHECK(NSEqualSizes(narrow, [clock intrinsicContentSize]));
        [clock setStringValue:@"10:01:01 of 12:00:00"];
        CHECK([clock intrinsicContentSize].width > narrow.width + 20);
        [clock setStringValue:same[0]];
        spin(0.3);
        NSRect windowFrame = [window frame];
        NSRect clockFrame = [clock frame];
        CHECK(NSWidth(clockFrame) > 0);

        // 1. A scrubber moved and a clock set to a text of the same width, once per display cycle: nothing is solved.
        canaryReads = 0;
        for (int i = 1; i <= 30; i++) {
            [scrubber setDoubleValue:i];
            [clock setStringValue:same[i % 2]];
            spin(0.03);
        }
        fprintf(stderr, "30 same-size changes: canary reads %ld\n", canaryReads);
        CHECK(canaryReads == 0);
        CHECK(NSEqualRects([window frame], windowFrame));
        CHECK(NSEqualRects([clock frame], clockFrame));

        // 2. Invalidating the size of a view that did not change does not solve either, and still updates its constraints.
        probeConstraintUpdates = 0;
        [external invalidateIntrinsicContentSize];
        spin(0.1);
        CHECK(probeConstraintUpdates == 1);
        CHECK(canaryReads == 0);

        // 3. A real change is solved: the window fit and the layout read the canary once each. The window is first made
        // as wide as the widest text needs, so that none of the changes below resizes it.
        NSString *wide = @"10:01:01 of 12:00:00 (long)", *medium = @"10:01:01 of 12:00:00";
        [clock setStringValue:wide];
        spin(0.3);
        CHECK(NSWidth([content bounds]) >= 20 + [clock intrinsicContentSize].width + 20 - 1);
        canaryReads = 0;
        [clock setStringValue:medium];
        spin(0.2);
        long perSolve = canaryReads;
        CHECK(perSolve >= 1);
        canaryReads = 0;
        for (int i = 0; i < 10; i++) {
            [clock setStringValue:i % 2 ? medium : wide];
            spin(0.1);
            // the clock got the width of its new text
            CHECK(fabs(NSWidth([clock frame]) - [clock intrinsicContentSize].width) < 1);
        }
        fprintf(stderr, "10 real changes: canary reads %ld (one change reads it %ld times)\n", canaryReads, perSolve);
        CHECK(canaryReads == 10 * perSolve);

        // 4. A size that changes after the invalidation, before the display cycle, is the size that is read.
        spin(0.2);
        externalWidth = 60;
        [external invalidateIntrinsicContentSize];
        externalWidth = 150;
        spin(0.2);
        CHECK(NSWidth([external frame]) == 150);
        // 5. A same-size invalidation and a real change in one cycle: the real change is solved.
        [scrubber setDoubleValue:50];
        [clock setStringValue:same[1]];
        externalWidth = 90;
        [external invalidateIntrinsicContentSize];
        spin(0.2);
        CHECK(NSWidth([external frame]) == 90);
        // 6. A size that changes and changes back within one cycle is the size the last solve used: nothing to solve.
        clockFrame = [clock frame];
        canaryReads = 0;
        [clock setStringValue:medium];
        [clock setStringValue:same[1]];
        spin(0.2);
        CHECK(canaryReads == 0);
        CHECK(NSEqualRects([clock frame], clockFrame));

        // 7. -fittingSize reads the same constraints as the window fit, and must not stand in for it.
        [clock setStringValue:@"a text that is much wider than the window is, a text that is much wider than the window is, "
                              @"a text that is much wider than the window is, a text that is much wider than the window is"];
        (void) [content fittingSize];
        spin(0.3);
        CHECK(NSWidth([content bounds]) >= 20 + [clock intrinsicContentSize].width + 20 - 1);

        [window orderOut:nil];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
