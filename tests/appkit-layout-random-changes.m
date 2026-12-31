// Copyright (C) 2026 Lubos Dolezel
//
// The layout engine reads a view again only when AppKit tells it of a change. After each of many random changes to a view
// tree has been laid out, everything is read again: that must find nothing the pass before did not know, so nothing is
// solved and no frame changes. Arguments: the number of changes, the seed. No ARC. Needs Darling's DarlingLayoutSolveStatistics
// and DarlingLayoutInputsChanged; skipped (77) without them.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { uint64_t passes, rebuilds, tierSolves, unchanged; } SolveCounts;
static SolveCounts (*statistics)(id root, int kind);
static void (*everythingChanged)(void), (*somethingChanged)(void);

static uint64_t state;
static unsigned pick(unsigned n) {
    state ^= state << 13; state ^= state >> 7; state ^= state << 17;
    return (unsigned) ((state >> 11) % n);
}

@interface Sized : NSView {
@public
    NSSize size;
}
@end
@implementation Sized
- (BOOL) isFlipped { return YES; }
- (NSSize) intrinsicContentSize { return size; }
@end

static void collect(NSView *view, NSMutableArray *list) {
    [list addObject: view];
    // What a control or a scroll view has inside is its own.
    if ([view isKindOfClass: [NSControl class]])
        return;
    for (NSView *subview in [view subviews])
        collect(subview, list);
}

static NSView *newView(void) {
    NSRect frame = NSMakeRect(pick(100), pick(100), 20 + pick(100), 10 + pick(60));
    NSView *view;
    switch (pick(8)) {
    case 0: {
        NSTextField *label = [[[NSTextField alloc] initWithFrame: frame] autorelease];
        [label setBezeled: NO];
        [label setEditable: NO];
        [label setStringValue: @"some words"];
        [[label cell] setWraps: pick(2)];
        view = label;
        break;
    }
    case 1: {
        NSButton *button = [[[NSButton alloc] initWithFrame: frame] autorelease];
        [button setTitle: @"title"];
        view = button;
        break;
    }
    case 2: {
        NSStackView *stack = [[[NSStackView alloc] initWithFrame: frame] autorelease];
        for (int i = 0; i < 3; i++) {
            Sized *part = [[[Sized alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] autorelease];
            part->size = NSMakeSize(10 + pick(30), 10 + pick(30));
            [stack addView: part inGravity: NSStackViewGravityLeading];
        }
        view = stack;
        break;
    }
    default: {
        Sized *sized = [[[Sized alloc] initWithFrame: frame] autorelease];
        sized->size = pick(3) ? NSMakeSize(pick(90), pick(50)) : NSMakeSize(-1, -1);
        view = sized;
    }
    }
    [view setTranslatesAutoresizingMaskIntoConstraints: pick(4) == 0];
    [view setAutoresizingMask: pick(3) ? 0 : NSViewWidthSizable];
    return view;
}

static NSView *commonAncestor(NSView *a, NSView *b) {
    while (![b isDescendantOf: a])
        a = [a superview];
    return a;
}

static void constrain(NSArray *views) {
    static const NSLayoutAttribute along[] = {NSLayoutAttributeLeading, NSLayoutAttributeTrailing, NSLayoutAttributeCenterX, NSLayoutAttributeLeft};
    static const NSLayoutAttribute down[] = {NSLayoutAttributeTop, NSLayoutAttributeBottom, NSLayoutAttributeCenterY, NSLayoutAttributeBaseline};
    NSView *a = [views objectAtIndex: pick((unsigned) [views count])], *b = [views objectAtIndex: pick((unsigned) [views count])];
    NSLayoutConstraint *constraint;
    if (a == b || pick(3) == 0)
        constraint = [NSLayoutConstraint constraintWithItem: a attribute: NSLayoutAttributeWidth + pick(2)
                                                  relatedBy: (NSLayoutRelation) ((int) pick(3) - 1)
                                                     toItem: nil attribute: NSLayoutAttributeNotAnAttribute multiplier: 1 constant: pick(150)];
    else {
        const NSLayoutAttribute *axis = pick(2) ? along : down;
        constraint = [NSLayoutConstraint constraintWithItem: a attribute: axis[pick(4)] relatedBy: (NSLayoutRelation) ((int) pick(3) - 1)
                                                     toItem: b attribute: axis[pick(4)] multiplier: 1 constant: pick(40)];
    }
    // Optional ones cannot contradict each other.
    [constraint setPriority: 100 + pick(850)];
    [commonAncestor(a, a == b || [constraint secondItem] == nil ? a : b) addConstraint: constraint];
}

static void change(NSView *host) {
    NSMutableArray *views = [NSMutableArray array], *constraints = [NSMutableArray array];
    collect(host, views);
    for (NSView *view in views)
        [constraints addObjectsFromArray: [view constraints]];
    NSView *view = [views objectAtIndex: pick((unsigned) [views count])];
    NSLayoutConstraint *constraint = [constraints count] ? [constraints objectAtIndex: pick((unsigned) [constraints count])] : nil;
    NSLayoutConstraintOrientation axis = pick(2) ? NSLayoutConstraintOrientationHorizontal : NSLayoutConstraintOrientationVertical;
    NSView *superview = [view superview];
    BOOL arranged = [superview isKindOfClass: [NSStackView class]];
    switch (pick(22)) {
    case 0: case 1: [constraint setConstant: pick(120)]; break;
    case 2: [constraint setPriority: [constraint priority] < NSLayoutPriorityRequired ? 100 + pick(850) : NSLayoutPriorityRequired]; break;
    case 3: if ([constraint priority] < NSLayoutPriorityRequired) [constraint setActive: NO]; break;
    case 4: case 5: case 6: constrain(views); break;
    case 7:
        if ([view isKindOfClass: [Sized class]]) {
            ((Sized *) view)->size = NSMakeSize(pick(100), pick(60));
            [view invalidateIntrinsicContentSize];
        }
        break;
    case 8: [view invalidateIntrinsicContentSize]; break;
    case 9: [view setContentHuggingPriority: 100 + pick(800) forOrientation: axis]; break;
    case 10: [view setContentCompressionResistancePriority: 100 + pick(800) forOrientation: axis]; break;
    case 11: [view setFrame: NSMakeRect(pick(100), pick(100), 10 + pick(300), 10 + pick(200))]; break;
    case 12: if (view != host && !arranged) [view setTranslatesAutoresizingMaskIntoConstraints: ![view translatesAutoresizingMaskIntoConstraints]]; break;
    case 13: case 14:
        if ([views count] < 40 && ![view isKindOfClass: [NSControl class]] && ![view isKindOfClass: [NSStackView class]])
            [view addSubview: newView()];
        break;
    case 15: if (view != host && !arranged && [views count] > 8) [view removeFromSuperview]; break;
    case 16:
        if (view != host && !arranged) {
            [[view retain] autorelease];
            [superview addSubview: view positioned: pick(2) ? NSWindowBelow : NSWindowAbove relativeTo: nil];
        }
        break;
    case 17: if ([view isKindOfClass: [NSTextField class]]) [(NSTextField *) view setStringValue: pick(2) ? @"other words, more of them" : @"few"]; break;
    case 18: if ([view isKindOfClass: [NSButton class]]) [[(NSButton *) view cell] setTitle: pick(2) ? @"a longer title" : @"t"]; break;
    case 19:
        if ([view isKindOfClass: [NSStackView class]]) {
            if (pick(2)) [(NSStackView *) view setSpacing: pick(20)];
            else [(NSStackView *) view setOrientation: pick(2) ? NSUserInterfaceLayoutOrientationVertical : NSUserInterfaceLayoutOrientationHorizontal];
        }
        break;
    case 20: [view setHidden: ![view isHidden]]; break;
    case 21: [view setAutoresizingMask: pick(2) ? NSViewWidthSizable : NSViewHeightSizable | NSViewMinXMargin]; break;
    }
}

static NSArray *frames(NSView *host) {
    NSMutableArray *views = [NSMutableArray array], *result = [NSMutableArray array];
    collect(host, views);
    for (NSView *view in views)
        [result addObject: [NSValue valueWithRect: [view frame]]];
    return result;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    statistics = (SolveCounts (*)(id, int)) dlsym(RTLD_DEFAULT, "DarlingLayoutSolveStatistics");
    everythingChanged = (void (*)(void)) dlsym(RTLD_DEFAULT, "DarlingLayoutInputsChanged");
    somethingChanged = (void (*)(void)) dlsym(RTLD_DEFAULT, "DarlingLayoutViewInputsChanged");
    if (somethingChanged == NULL || statistics == NULL || everythingChanged == NULL) {
        printf("SKIP: needs the statistics of Darling's layout engine\n");
        return 77;
    }
    int count = argc > 1 ? atoi(argv[1]) : 1500, failures = 0, compared = 0, solved = 0;
    unsigned first = argc > 2 ? atoi(argv[2]) : 1;
    for (unsigned seed = first; seed < first + 10 && failures < 5; seed++) {
        state = seed * 0x9e3779b97f4a7c15ull + 1;
        Sized *host = [[Sized alloc] initWithFrame: NSMakeRect(0, 0, 500, 400)];
        host->size = NSMakeSize(-1, -1);
        for (int i = 0; i < 6; i++)
            [host addSubview: newView()];
        for (int step = 0; step < count / 10 && failures < 5; step++) {
            NSAutoreleasePool *inner = [[NSAutoreleasePool alloc] init];
            for (unsigned i = 0, n = 1 + pick(3); i < n; i++)
                change(host);
            uint64_t start = statistics(host, 0).tierSolves;
            [host layoutSubtreeIfNeeded];
            // The frames that a pass sets can be what the next one starts from, for a view that keeps its place. Passes are
            // made until there is nothing left to solve.
            BOOL settled = NO;
            for (int i = 0; i < 8 && !settled; i++) {
                SolveCounts before = statistics(host, 0);
                somethingChanged();
                [host layoutSubtreeIfNeeded];
                SolveCounts after = statistics(host, 0);
                settled = after.tierSolves == before.tierSolves && after.rebuilds == before.rebuilds;
            }
            solved += statistics(host, 0).tierSolves != start;
            if (settled) {
                SolveCounts before = statistics(host, 0);
                NSArray *old = frames(host);
                everythingChanged();
                [host layoutSubtreeIfNeeded];
                SolveCounts after = statistics(host, 0);
                compared += after.passes != before.passes;
                BOOL same = after.tierSolves == before.tierSolves && after.rebuilds == before.rebuilds;
                if (!same || ![old isEqualToArray: frames(host)]) {
                    printf("FAIL seed %u, step %d: %s\n", seed, step, same ? "other frames" : "reading everything found a change");
                    failures++;
                }
            }
            [inner release];
        }
        [host release];
    }
    printf("%d changes solved, %d passes that read everything\n", solved, compared);
    if (compared < count / 2 || solved < count / 4) {
        printf("FAIL too few\n");
        failures++;
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    [pool release];
    return failures != 0;
}
