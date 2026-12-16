// Verifies that autoresizing constraint translation in DarlingLayout preserves
// minY/minX origin when NSViewNotSizable is used, in both unflipped and flipped
// superviews, and places min/max flexible margins and sizable extents on the
// expected edges (observed through constraints on tamic=NO sibling trackers).
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c, ...) do {                                                    \
    if (!(c)) {                                                               \
        failures++;                                                           \
        fprintf(stderr, "FAIL line %d (%s): ", __LINE__, #c);                 \
        fprintf(stderr, __VA_ARGS__);                                         \
        fprintf(stderr, "\n");                                                \
    }                                                                         \
} while (0)

@interface FlippedBox : NSView
@end
@implementation FlippedBox
- (BOOL)isFlipped { return YES; }
@end

static BOOL approxRect(NSRect a, NSRect b)
{
    return fabs(a.origin.x - b.origin.x) < 0.5 &&
           fabs(a.origin.y - b.origin.y) < 0.5 &&
           fabs(a.size.width - b.size.width) < 0.5 &&
           fabs(a.size.height - b.size.height) < 0.5;
}

static NSView *makeChild(NSRect frame, NSUInteger mask)
{
    NSView *v = [[[NSView alloc] initWithFrame:frame] autorelease];
    [v setTranslatesAutoresizingMaskIntoConstraints:YES];
    [v setAutoresizingMask:mask];
    return v;
}

static NSView *makeTracker(NSView *parent, NSView *target, CGFloat width)
{
    NSView *tracker = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    [tracker setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:tracker];
    [NSLayoutConstraint activateConstraints:@[
        [[tracker topAnchor] constraintEqualToAnchor:[target topAnchor]],
        [[tracker bottomAnchor] constraintEqualToAnchor:[target bottomAnchor]],
        [[tracker leadingAnchor] constraintEqualToAnchor:[target trailingAnchor]],
        [[tracker widthAnchor] constraintEqualToConstant:width],
    ]];
    return tracker;
}

static NSView *makeMatchedTracker(NSView *parent, NSView *target)
{
    NSView *tracker = [[[NSView alloc] initWithFrame:NSZeroRect] autorelease];
    [tracker setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:tracker];
    [NSLayoutConstraint activateConstraints:@[
        [[tracker topAnchor] constraintEqualToAnchor:[target topAnchor]],
        [[tracker bottomAnchor] constraintEqualToAnchor:[target bottomAnchor]],
        [[tracker leadingAnchor] constraintEqualToAnchor:[target leadingAnchor]],
        [[tracker trailingAnchor] constraintEqualToAnchor:[target trailingAnchor]],
    ]];
    return tracker;
}

static NSWindow *makeHostWindow(void)
{
    return [[[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 300, 200)
                  styleMask:NSWindowStyleMaskBorderless
                    backing:NSBackingStoreBuffered
                      defer:NO] autorelease];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        // Case 1: Unflipped superview, NSViewNotSizable, shrink (41 -> 27) and grow (27 -> 60).
        {
            NSWindow *win = makeHostWindow();
            NSView *content = [win contentView];

            NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 41)] autorelease];
            [parent setTranslatesAutoresizingMaskIntoConstraints:NO];
            [content addSubview:parent];

            NSView *sep = makeChild(NSMakeRect(0, 3, 1, 21), NSViewNotSizable);
            NSView *btn = makeChild(NSMakeRect(1, 0, 30, 27), NSViewNotSizable);
            [parent addSubview:sep];
            [parent addSubview:btn];
            NSView *sepTracker = makeTracker(parent, sep, 10);
            NSView *btnTracker = makeTracker(parent, btn, 10);

            NSLayoutConstraint *widthC =
                [[parent widthAnchor] constraintEqualToConstant:200];
            NSLayoutConstraint *heightC =
                [[parent heightAnchor] constraintEqualToConstant:27];
            [NSLayoutConstraint activateConstraints:@[
                [[parent leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
                [[parent topAnchor] constraintEqualToAnchor:[content topAnchor]],
                widthC,
                heightC,
            ]];

            [win layoutIfNeeded];

            CHECK(approxRect([parent frame], NSMakeRect(0, [content frame].size.height - 27, 200, 27)),
                  "case 1 shrink parent=%s", [NSStringFromRect([parent frame]) UTF8String]);
            CHECK(approxRect([sepTracker frame], NSMakeRect(1, 3, 10, 21)),
                  "case 1 shrink sepTracker=%s", [NSStringFromRect([sepTracker frame]) UTF8String]);
            CHECK(approxRect([btnTracker frame], NSMakeRect(31, 0, 10, 27)),
                  "case 1 shrink btnTracker=%s", [NSStringFromRect([btnTracker frame]) UTF8String]);

            [heightC setConstant:60];
            [win layoutIfNeeded];

            CHECK(approxRect([parent frame], NSMakeRect(0, [content frame].size.height - 60, 200, 60)),
                  "case 1 grow parent=%s", [NSStringFromRect([parent frame]) UTF8String]);
            CHECK(approxRect([sepTracker frame], NSMakeRect(1, 3, 10, 21)),
                  "case 1 grow sepTracker=%s", [NSStringFromRect([sepTracker frame]) UTF8String]);
            CHECK(approxRect([btnTracker frame], NSMakeRect(31, 0, 10, 27)),
                  "case 1 grow btnTracker=%s", [NSStringFromRect([btnTracker frame]) UTF8String]);
        }

        // Case 2: Unflipped superview, flexible Y masks on shrink 41 -> 27.
        {
            NSWindow *win = makeHostWindow();
            NSView *content = [win contentView];

            NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 41)] autorelease];
            [parent setTranslatesAutoresizingMaskIntoConstraints:NO];
            [content addSubview:parent];

            NSView *minYFlex = makeChild(NSMakeRect(0, 14, 30, 27), NSViewMinYMargin);
            NSView *maxYFlex = makeChild(NSMakeRect(40, 0, 30, 27), NSViewMaxYMargin);
            NSView *heightFlex = makeChild(NSMakeRect(80, 5, 30, 27), NSViewHeightSizable);
            NSView *bothYFlex = makeChild(NSMakeRect(120, 7, 30, 27),
                                          NSViewMinYMargin | NSViewMaxYMargin);
            [parent addSubview:minYFlex];
            [parent addSubview:maxYFlex];
            [parent addSubview:heightFlex];
            [parent addSubview:bothYFlex];

            NSView *minYFlexTracker = makeTracker(parent, minYFlex, 10);
            NSView *maxYFlexTracker = makeTracker(parent, maxYFlex, 10);
            NSView *heightFlexTracker = makeTracker(parent, heightFlex, 10);
            NSView *bothYFlexTracker = makeTracker(parent, bothYFlex, 10);

            [NSLayoutConstraint activateConstraints:@[
                [[parent leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
                [[parent topAnchor] constraintEqualToAnchor:[content topAnchor]],
                [[parent widthAnchor] constraintEqualToConstant:200],
                [[parent heightAnchor] constraintEqualToConstant:27],
            ]];

            [win layoutIfNeeded];

            CHECK(approxRect([minYFlexTracker frame], NSMakeRect(30, 0, 10, 27)),
                  "case 2 minYFlexTracker=%s", [NSStringFromRect([minYFlexTracker frame]) UTF8String]);
            CHECK(approxRect([maxYFlexTracker frame], NSMakeRect(70, 0, 10, 27)),
                  "case 2 maxYFlexTracker=%s", [NSStringFromRect([maxYFlexTracker frame]) UTF8String]);
            CHECK(approxRect([heightFlexTracker frame], NSMakeRect(110, 5, 10, 13)),
                  "case 2 heightFlexTracker=%s", [NSStringFromRect([heightFlexTracker frame]) UTF8String]);
            CHECK(approxRect([bothYFlexTracker frame], NSMakeRect(150, 0, 10, 27)),
                  "case 2 bothYFlexTracker=%s", [NSStringFromRect([bothYFlexTracker frame]) UTF8String]);
        }

        // Case 3: Flipped superview, asymmetric geometry (shrink 41 -> 27) distinguishing
        // NSViewNotSizable, NSViewMinYMargin, and NSViewMaxYMargin from unflipped branches.
        {
            NSWindow *win = makeHostWindow();
            NSView *content = [win contentView];

            FlippedBox *parent = [[[FlippedBox alloc] initWithFrame:NSMakeRect(0, 0, 200, 41)] autorelease];
            [parent setTranslatesAutoresizingMaskIntoConstraints:NO];
            [content addSubview:parent];

            NSView *fixedChild = makeChild(NSMakeRect(1, 3, 30, 20), NSViewNotSizable);
            NSView *minYFlexChild = makeChild(NSMakeRect(40, 14, 30, 20), NSViewMinYMargin);
            NSView *maxYFlexChild = makeChild(NSMakeRect(80, 3, 30, 20), NSViewMaxYMargin);
            [parent addSubview:fixedChild];
            [parent addSubview:minYFlexChild];
            [parent addSubview:maxYFlexChild];
            NSView *fixedTracker = makeTracker(parent, fixedChild, 10);
            NSView *minYFlexTracker = makeTracker(parent, minYFlexChild, 10);
            NSView *maxYFlexTracker = makeTracker(parent, maxYFlexChild, 10);

            [NSLayoutConstraint activateConstraints:@[
                [[parent leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
                [[parent topAnchor] constraintEqualToAnchor:[content topAnchor]],
                [[parent widthAnchor] constraintEqualToConstant:200],
                [[parent heightAnchor] constraintEqualToConstant:27],
            ]];

            [win layoutIfNeeded];

            CHECK(approxRect([fixedTracker frame], NSMakeRect(31, 3, 10, 20)),
                  "case 3 fixedTracker=%s", [NSStringFromRect([fixedTracker frame]) UTF8String]);
            CHECK(approxRect([minYFlexTracker frame], NSMakeRect(70, 0, 10, 20)),
                  "case 3 minYFlexTracker=%s", [NSStringFromRect([minYFlexTracker frame]) UTF8String]);
            CHECK(approxRect([maxYFlexTracker frame], NSMakeRect(110, 3, 10, 20)),
                  "case 3 maxYFlexTracker=%s", [NSStringFromRect([maxYFlexTracker frame]) UTF8String]);
        }

        // Case 4: Unflipped superview, X axis NSViewNotSizable and NSViewMinXMargin on shrink 200 -> 120.
        {
            NSWindow *win = makeHostWindow();
            NSView *content = [win contentView];

            NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 40)] autorelease];
            [parent setTranslatesAutoresizingMaskIntoConstraints:NO];
            [content addSubview:parent];

            NSView *fixedX = makeChild(NSMakeRect(10, 0, 30, 27), NSViewNotSizable);
            NSView *minXFlex = makeChild(NSMakeRect(160, 0, 30, 27), NSViewMinXMargin);
            [parent addSubview:fixedX];
            [parent addSubview:minXFlex];
            NSView *fixedXTracker = makeMatchedTracker(parent, fixedX);
            NSView *minXFlexTracker = makeMatchedTracker(parent, minXFlex);

            [NSLayoutConstraint activateConstraints:@[
                [[parent leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
                [[parent topAnchor] constraintEqualToAnchor:[content topAnchor]],
                [[parent widthAnchor] constraintEqualToConstant:120],
                [[parent heightAnchor] constraintEqualToConstant:40],
            ]];

            [win layoutIfNeeded];

            CHECK(approxRect([fixedXTracker frame], NSMakeRect(10, 0, 30, 27)),
                  "case 4 fixedXTracker=%s", [NSStringFromRect([fixedXTracker frame]) UTF8String]);
            CHECK(approxRect([minXFlexTracker frame], NSMakeRect(80, 0, 30, 27)),
                  "case 4 minXFlexTracker=%s", [NSStringFromRect([minXFlexTracker frame]) UTF8String]);
        }
    }

    if (failures) {
        printf("%d failure(s)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
