// A constraint-based container whose constraints mention its own coordinates
// only relative to its subviews or owned layout guides is still underconstrained
// with respect to the layout root and must keep its frame origin on that axis.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface COFlippedView : NSView
@end
@implementation COFlippedView
- (BOOL) isFlipped { return YES; }
@end

static BOOL approxRect(NSRect a, NSRect b)
{
    return fabs(a.origin.x - b.origin.x) < 0.5 &&
           fabs(a.origin.y - b.origin.y) < 0.5 &&
           fabs(a.size.width - b.size.width) < 0.5 &&
           fabs(a.size.height - b.size.height) < 0.5;
}

static void runUnflippedTestNavigatorCase(void)
{
    NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 1000)] autorelease];
    NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 272, 913)] autorelease];
    [root addSubview:parent];

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(0, 875, 272, 38)] autorelease];
    [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:bar];

    NSView *border = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 272, 1)] autorelease];
    [bar addSubview:border];

    NSView *stack = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [stack setTranslatesAutoresizingMaskIntoConstraints:NO];
    [bar addSubview:stack];

    NSView *btn = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [btn setTranslatesAutoresizingMaskIntoConstraints:NO];
    [stack addSubview:btn];

    [NSLayoutConstraint activateConstraints:@[
        [[bar leadingAnchor] constraintEqualToAnchor:[parent leadingAnchor]],
        [[bar trailingAnchor] constraintEqualToAnchor:[parent trailingAnchor]],
        [[bar heightAnchor] constraintEqualToConstant:38],
        [[stack leadingAnchor] constraintEqualToAnchor:[bar leadingAnchor] constant:5],
        [[stack trailingAnchor] constraintEqualToAnchor:[bar trailingAnchor] constant:-5],
        [[stack heightAnchor] constraintEqualToAnchor:[bar heightAnchor]],
        [[stack centerYAnchor] constraintEqualToAnchor:[bar centerYAnchor]],
        [[btn widthAnchor] constraintEqualToConstant:100],
        [[btn heightAnchor] constraintEqualToConstant:22],
        [[btn leadingAnchor] constraintEqualToAnchor:[stack leadingAnchor] constant:3],
        [[btn centerYAnchor] constraintEqualToAnchor:[stack centerYAnchor]],
    ]];

    [root layoutSubtreeIfNeeded];

    CHECK(approxRect([bar frame], NSMakeRect(0, 875, 272, 38)));
    CHECK(approxRect([stack frame], NSMakeRect(5, 0, 262, 38)));
    CHECK(approxRect([btn frame], NSMakeRect(3, 8, 100, 22)));
}

static void runFlippedSuperviewCase(void)
{
    NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 600)] autorelease];
    COFlippedView *parent = [[[COFlippedView alloc] initWithFrame:NSMakeRect(100, 80, 272, 400)] autorelease];
    [root addSubview:parent];

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(0, 20, 272, 38)] autorelease];
    [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:bar];

    NSView *stack = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [stack setTranslatesAutoresizingMaskIntoConstraints:NO];
    [bar addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [[bar leadingAnchor] constraintEqualToAnchor:[parent leadingAnchor]],
        [[bar trailingAnchor] constraintEqualToAnchor:[parent trailingAnchor]],
        [[bar heightAnchor] constraintEqualToConstant:38],
        [[stack leadingAnchor] constraintEqualToAnchor:[bar leadingAnchor] constant:5],
        [[stack trailingAnchor] constraintEqualToAnchor:[bar trailingAnchor] constant:-5],
        [[stack heightAnchor] constraintEqualToAnchor:[bar heightAnchor]],
        [[stack centerYAnchor] constraintEqualToAnchor:[bar centerYAnchor]],
    ]];

    [root layoutSubtreeIfNeeded];

    CHECK(approxRect([bar frame], NSMakeRect(0, 20, 272, 38)));
    CHECK(approxRect([stack frame], NSMakeRect(5, 0, 262, 38)));
}

static void runXAxisMirrorCase(void)
{
    NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
    NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(100, 50, 300, 200)] autorelease];
    [root addSubview:parent];

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(50, 0, 100, 200)] autorelease];
    [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:bar];

    NSView *inner = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [inner setTranslatesAutoresizingMaskIntoConstraints:NO];
    [bar addSubview:inner];

    [NSLayoutConstraint activateConstraints:@[
        [[bar topAnchor] constraintEqualToAnchor:[parent topAnchor]],
        [[bar bottomAnchor] constraintEqualToAnchor:[parent bottomAnchor]],
        [[bar widthAnchor] constraintEqualToConstant:100],
        [[inner widthAnchor] constraintEqualToConstant:40],
        [[inner heightAnchor] constraintEqualToConstant:20],
        [[inner centerXAnchor] constraintEqualToAnchor:[bar centerXAnchor]],
        [[inner centerYAnchor] constraintEqualToAnchor:[bar centerYAnchor]],
    ]];

    [root layoutSubtreeIfNeeded];

    CHECK(fabs([bar frame].origin.x - 50) < 0.5);
    CHECK(approxRect([bar frame], NSMakeRect(50, 0, 100, 200)));
    CHECK(fabs([inner frame].origin.x - 30) < 0.5);
    CHECK(approxRect([inner frame], NSMakeRect(30, 90, 40, 20)));
}

static void runDescendantAnchoredOutsideCase(void)
{
    NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)] autorelease];
    NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)] autorelease];
    [root addSubview:parent];

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(0, 10, 200, 40)] autorelease];
    [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:bar];

    NSView *child = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints:NO];
    [bar addSubview:child];

    [NSLayoutConstraint activateConstraints:@[
        [[bar leadingAnchor] constraintEqualToAnchor:[parent leadingAnchor]],
        [[bar widthAnchor] constraintEqualToConstant:200],
        [[bar heightAnchor] constraintEqualToConstant:40],
        [[child topAnchor] constraintEqualToAnchor:[bar topAnchor]],
        [[child heightAnchor] constraintEqualToConstant:20],
        [[child widthAnchor] constraintEqualToConstant:100],
        [[child leadingAnchor] constraintEqualToAnchor:[bar leadingAnchor]],
        [[child topAnchor] constraintEqualToAnchor:[parent topAnchor] constant:15],
    ]];

    [root layoutSubtreeIfNeeded];

    CHECK(approxRect([bar frame], NSMakeRect(0, 245, 200, 40)));
}

static void runLayoutGuideCase(void)
{
    NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 600, 1000)] autorelease];
    NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 272, 913)] autorelease];
    [root addSubview:parent];

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(0, 875, 272, 38)] autorelease];
    [bar setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:bar];

    NSLayoutGuide *guide = [[[NSLayoutGuide alloc] init] autorelease];
    [bar addLayoutGuide:guide];

    NSView *child = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [child setTranslatesAutoresizingMaskIntoConstraints:NO];
    [bar addSubview:child];

    [NSLayoutConstraint activateConstraints:@[
        [[bar leadingAnchor] constraintEqualToAnchor:[parent leadingAnchor]],
        [[bar trailingAnchor] constraintEqualToAnchor:[parent trailingAnchor]],
        [[bar heightAnchor] constraintEqualToConstant:38],
        [[guide leadingAnchor] constraintEqualToAnchor:[bar leadingAnchor]],
        [[guide trailingAnchor] constraintEqualToAnchor:[bar trailingAnchor]],
        [[guide heightAnchor] constraintEqualToAnchor:[bar heightAnchor]],
        [[guide centerYAnchor] constraintEqualToAnchor:[bar centerYAnchor]],
        [[child leadingAnchor] constraintEqualToAnchor:[bar leadingAnchor] constant:5],
        [[child widthAnchor] constraintEqualToConstant:100],
        [[child heightAnchor] constraintEqualToConstant:20],
        [[child centerYAnchor] constraintEqualToAnchor:[guide centerYAnchor]],
    ]];

    [root layoutSubtreeIfNeeded];

    CHECK(fabs([bar frame].origin.y - 875) < 0.5);
    CHECK(approxRect([bar frame], NSMakeRect(0, 875, 272, 38)));
    CHECK(approxRect([child frame], NSMakeRect(5, 9, 100, 20)));
}

static void runSiblingFollowsUnanchoredMoveCase(void)
{
    NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 400)
                                                    styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO] autorelease];
    NSView *content = [window contentView];
    NSView *parent = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)] autorelease];
    [content addSubview:parent];

    NSView *a = [[[NSView alloc] initWithFrame:NSMakeRect(10, 20, 40, 20)] autorelease];
    [a setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:a];

    NSView *b = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
    [b setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:b];

    [NSLayoutConstraint activateConstraints:@[
        [[a widthAnchor] constraintEqualToConstant:40],
        [[a heightAnchor] constraintEqualToConstant:20],
        [[b widthAnchor] constraintEqualToConstant:30],
        [[b heightAnchor] constraintEqualToConstant:20],
        [[b leadingAnchor] constraintEqualToAnchor:[a trailingAnchor] constant:10],
        [[b topAnchor] constraintEqualToAnchor:[a topAnchor]],
    ]];

    [window layoutIfNeeded];
    CHECK(approxRect([a frame], NSMakeRect(10, 20, 40, 20)));
    CHECK(approxRect([b frame], NSMakeRect(60, 20, 30, 20)));

    [a setFrameOrigin:NSMakePoint(50, 70)];
    [window layoutIfNeeded];
    CHECK(approxRect([a frame], NSMakeRect(50, 70, 40, 20)));
    CHECK(approxRect([b frame], NSMakeRect(100, 70, 30, 20)));
}

int main(void)
{
    @autoreleasepool
    {
        [NSApplication sharedApplication];
        runUnflippedTestNavigatorCase();
        runFlippedSuperviewCase();
        runXAxisMirrorCase();
        runDescendantAnchoredOutsideCase();
        runLayoutGuideCase();
        runSiblingFollowsUnanchoredMoveCase();
    }
    if (failures)
        return 1;
    printf("PASS\n");
    return 0;
}
