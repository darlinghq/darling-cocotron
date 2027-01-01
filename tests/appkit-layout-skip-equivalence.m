// Copyright (C) 2026 Lubos Dolezel
//
// Skipping a layout pass for an intrinsic size that did not change must not change where the views end up. A window
// with a stack view of labels and controls is driven through a fixed pseudo-random sequence of changes (texts of the
// same and of another width, control values, invalidated sizes, hidden views, spacing, a font, a button title). After
// every change and its display cycles the frames of all views must be those of a window built from scratch from the
// same state and the same size (a window does not shrink by itself), which does not depend on what was skipped on the
// way. Zero mismatches is Darling's own requirement: macOS 26.7.3 has 5 of 120. With a path argument the frames after every
// change are also written there, so that two builds of AppKit can be compared with diff.
//
// Build: clang -fobjc-arc -framework AppKit appkit-layout-skip-equivalence.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { LabelCount = 3, Pool = 7 };
static NSString *const texts[Pool] = {@"0:01", @"0:02", @"0:03", @"10:01:01", @"x", @"a longer text here", @""};

typedef struct {
    int text[LabelCount];
    BOOL hidden[LabelCount];
    double slider, stepper, level;
    int title;
    CGFloat spacing, fontSize;
} State;

static NSString *const titles[3] = {@"Play", @"Pause", @"Play from the beginning"};

typedef struct {
    NSWindow *window;
    NSTextField *labels[LabelCount];
    NSSlider *slider;
    NSStepper *stepper;
    NSLevelIndicator *level;
    NSButton *button;
    NSStackView *outer, *inner;
} Rig;

static NSTextField *makeLabel(void)
{
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSZeroRect];
    [field setEditable:NO];
    [field setBezeled:NO];
    [field setDrawsBackground:NO];
    return field;
}

static void apply(Rig *rig, const State *state)
{
    for (int i = 0; i < LabelCount; i++) {
        [rig->labels[i] setStringValue:texts[state->text[i]]];
        [rig->labels[i] setHidden:state->hidden[i]];
        [rig->labels[i] setFont:[NSFont systemFontOfSize:state->fontSize]];
    }
    [rig->slider setDoubleValue:state->slider];
    [rig->stepper setDoubleValue:state->stepper];
    [rig->level setDoubleValue:state->level];
    [rig->button setTitle:titles[state->title]];
    [rig->outer setSpacing:state->spacing];
}

static Rig build(const State *state, BOOL show, NSSize size)
{
    Rig rig;
    rig.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, size.width, size.height)
                                             styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                               backing:NSBackingStoreBuffered defer:NO];
    [rig.window setReleasedWhenClosed:NO];
    NSView *content = [rig.window contentView];
    for (int i = 0; i < LabelCount; i++)
        rig.labels[i] = makeLabel();
    rig.slider = [[NSSlider alloc] initWithFrame:NSZeroRect];
    [rig.slider setMinValue:0];
    [rig.slider setMaxValue:100];
    rig.stepper = [[NSStepper alloc] initWithFrame:NSZeroRect];
    rig.level = [[NSLevelIndicator alloc] initWithFrame:NSZeroRect];
    [rig.level setMinValue:0];
    [rig.level setMaxValue:10];
    rig.button = [NSButton buttonWithTitle:titles[0] target:nil action:NULL];
    rig.inner = [NSStackView stackViewWithViews:@[rig.labels[1], rig.labels[2]]];
    [rig.inner setOrientation:NSUserInterfaceLayoutOrientationVertical];
    rig.outer = [NSStackView stackViewWithViews:@[rig.labels[0], rig.slider, rig.stepper, rig.level, rig.button, rig.inner]];
    [rig.outer setOrientation:NSUserInterfaceLayoutOrientationHorizontal];
    [rig.outer setTranslatesAutoresizingMaskIntoConstraints:NO];
    [content addSubview:rig.outer];
    [[[rig.slider widthAnchor] constraintGreaterThanOrEqualToConstant:80] setActive:YES];
    [[[rig.level widthAnchor] constraintEqualToConstant:60] setActive:YES];
    [[[rig.outer leadingAnchor] constraintEqualToAnchor:[content leadingAnchor] constant:10] setActive:YES];
    [[[rig.outer trailingAnchor] constraintEqualToAnchor:[content trailingAnchor] constant:-10] setActive:YES];
    [[[rig.outer topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10] setActive:YES];
    [[[rig.outer bottomAnchor] constraintEqualToAnchor:[content bottomAnchor] constant:-10] setActive:YES];
    apply(&rig, state);
    if (show)
        [rig.window makeKeyAndOrderFront:nil];
    return rig;
}

static void spin(double seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event != nil)
            [NSApp sendEvent:event];
    }
}

static void snapshotView(NSView *view, int depth, NSMutableString *out)
{
    NSRect f = [view frame];
    [out appendFormat:@"%*s%s %.2f %.2f %.2f %.2f%s\n", depth * 2, "", object_getClassName(view), f.origin.x, f.origin.y,
                      f.size.width, f.size.height, [view isHidden] ? " hidden" : ""];
    for (NSView *sub in [view subviews])
        snapshotView(sub, depth + 1, out);
}

static NSString *snapshot(NSWindow *window)
{
    NSMutableString *out = [NSMutableString string];
    NSSize size = [[window contentView] bounds].size;
    [out appendFormat:@"content %.2f %.2f\n", size.width, size.height];
    snapshotView([window contentView], 0, out);
    return out;
}

static unsigned long long seed = 12345;
static int rnd(int n)
{
    seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
    return (int) ((seed >> 33) % (unsigned) n);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        FILE *trace = argc > 1 ? fopen(argv[1], "w") : NULL;
        State state = {{0, 3, 5}, {NO, NO, NO}, 10, 1, 2, 0, 8, 13};
        Rig live = build(&state, YES, NSMakeSize(300, 100));
        spin(0.4);

        int mismatches = 0, grown = 0;
        for (int step = 0; step < 120; step++) {
            int op = rnd(12);
            switch (op) {
            case 0: case 1: case 2: {
                int i = rnd(LabelCount);
                state.text[i] = rnd(3) == 0 ? rnd(Pool) : state.text[i] / 3 * 3 + rnd(3);   // mostly the same width
                if (state.text[i] >= Pool) state.text[i] = 0;
                [live.labels[i] setStringValue:texts[state.text[i]]];
                break;
            }
            case 3: state.slider = rnd(100); [live.slider setDoubleValue:state.slider]; break;
            case 4: state.stepper = rnd(50); [live.stepper setDoubleValue:state.stepper]; break;
            case 5: state.level = rnd(10); [live.level setDoubleValue:state.level]; break;
            case 6: {
                NSView *views[] = {live.labels[0], live.labels[1], live.slider, live.stepper, live.level, live.button, live.outer};
                [views[rnd(7)] invalidateIntrinsicContentSize];
                break;
            }
            case 7: state.title = rnd(3); [live.button setTitle:titles[state.title]]; break;
            case 8: {
                int i = rnd(LabelCount);
                state.hidden[i] = !state.hidden[i];
                [live.labels[i] setHidden:state.hidden[i]];
                break;
            }
            case 9: state.spacing = 4 + rnd(3) * 4; [live.outer setSpacing:state.spacing]; break;
            case 10: state.fontSize = 11 + rnd(3) * 2; for (int i = 0; i < LabelCount; i++) [live.labels[i] setFont:[NSFont systemFontOfSize:state.fontSize]]; break;
            case 11: [live.labels[rnd(LabelCount)] setNeedsUpdateConstraints:YES]; [live.outer setNeedsLayout:YES]; break;
            }
            spin(0.06);
            NSString *got = snapshot(live.window);
            if (trace) fprintf(trace, "step %d op %d\n%s", step, op, [got UTF8String]);

            // nothing here needs more height, so the window keeps the 100 points it was made with (macOS 26.7.3)
            if ([[live.window contentView] bounds].size.height != 100)
                grown++;

            // a window does not shrink by itself, so the fresh one starts at the size the live one has
            Rig fresh = build(&state, YES, [[live.window contentView] bounds].size);
            spin(0.15);
            NSString *want = snapshot(fresh.window);
            if ([[fresh.window contentView] bounds].size.height != 100)
                grown++;
            if (![got isEqualToString:want]) {
                mismatches++;
                if (mismatches <= 3)
                    fprintf(stderr, "step %d op %d differs from a fresh window\n--- live\n%s--- fresh\n%s", step, op,
                            [got UTF8String], [want UTF8String]);
            }
            [fresh.window orderOut:nil];
            [fresh.window close];
        }
        fprintf(stderr, "mismatches against a fresh window: %d of 120\n", mismatches);
        CHECK(mismatches == 0);
        CHECK(grown == 0);
        if (trace) fclose(trace);
        [live.window orderOut:nil];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
