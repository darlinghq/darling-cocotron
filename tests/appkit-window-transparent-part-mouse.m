// CFLAGS: -framework Foundation -framework AppKit -framework CoreGraphics -framework QuartzCore
// Copyright (C) 2026 Darling contributors
//
// A press on a transparent part of a window goes to what is below the window, if the window is not opaque and was never sent
// -setIgnoresMouseEvents:, and +[NSWindow windowNumberAtPoint:belowWindowWithWindowNumber:] names the window that gets it.
// This covers the QUIRK in CoreGraphics/CGSDrawnMask.h. The window draws by itself or with layers. What is visible has to
// take the press at any time: before the first frame is read, after an animation, a new size, and while it moves.
// The pointer is moved by appkit-window-transparent-part-mouse.sh (Wayland, KWin): "CLICK x y", "PRESS x y", "MOVE x y" and
// "RELEASE" ask for it there. See appkit-window-mouse-where-drawn-x11.m for X11. Not run on macOS: it shows windows and
// needs real input.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <unistd.h>

static int failures;
static NSWindow *below;
static NSPanel *panel;
static BOOL layers;
static const char *kind = "plain";

#define CHECK(cond, ...) \
    do { \
        BOOL ok_ = (cond); \
        printf("%s: ", ok_ ? "PASS" : "FAIL"); \
        printf(__VA_ARGS__); \
        printf("\n"); \
        failures += !ok_; \
    } while (0)

// The part at the top that is drawn, and one next to it with little alpha
@interface PartView : NSView {
@public
    CGFloat height, faintAlpha;
}
@end

@implementation PartView
- (BOOL) isFlipped {
    return YES;
}
- (void) drawRect: (NSRect) rect {
    [[NSColor clearColor] set];
    NSRectFill([self bounds]);
    [[NSColor redColor] set];
    NSRectFill(NSMakeRect(0, 0, [self bounds].size.width, height));
    [[NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: faintAlpha] set];
    NSRectFillUsingOperation(NSMakeRect(0, 160, [self bounds].size.width, 40), NSCompositeCopy);
}
@end

// Runs the loop until an event of one of these types comes, or for the time.
static NSEvent *waitFor(NSEventMask mask, NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]) != nil) {
        if (NSEventMaskFromType([event type]) & mask)
            return event;
        [NSApp sendEvent: event];
    }
    return nil;
}

// A point of the panel's frame, from its upper left corner
static NSPoint place(CGFloat x, CGFloat y) {
    return NSMakePoint(NSMinX([panel frame]) + x, NSMaxY([panel frame]) - y);
}

static void ask(const char *what, CGFloat x, CGFloat y) {
    NSPoint at = place(x, y);
    printf("%s %g %g\n", what, at.x, [[NSScreen mainScreen] frame].size.height - at.y);
}

static NSInteger found(CGFloat x, CGFloat y) {
    return [NSWindow windowNumberAtPoint: place(x, y) belowWindowWithWindowNumber: 0];
}

static void expect(CGFloat x, CGFloat y, NSWindow *window, const char *what) {
    ask("CLICK", x, y);
    NSEvent *event = waitFor(NSEventMaskLeftMouseDown, 4);
    CHECK(event != nil && [event window] == window, "%s: a press goes %s", kind, what);
    CHECK(found(x, y) == [window windowNumber], "%s: the lookup names the window of a press that goes %s", kind, what);
}

static PartView *makePanel(void) {
    panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(300, 400, 300, 200)
                                       styleMask: NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
    PartView *view = [[[PartView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    view->height = 40;
    [view setWantsLayer: layers];
    [panel setReleasedWhenClosed: NO];
    [panel setOpaque: NO];
    [panel setBackgroundColor: [NSColor clearColor]];
    [panel setContentView: view];
    [panel orderFrontRegardless];
    return view;
}

static PartView *showPanel(void) {
    PartView *view = makePanel();
    // Wherever the list has it at this moment. On X11 the window shows its own picture as soon as it is ordered in.
    if (layers || getenv("WAYLAND_DISPLAY") != NULL)
        CHECK(found(150, 120) == [panel windowNumber] ||
                  [NSWindow windowNumberAtPoint: place(150, 120) belowWindowWithWindowNumber: [below windowNumber]] == [panel windowNumber],
              "%s: the whole window counts before a frame is shown", kind);
    waitFor(0, 0.7);
    return view;
}

static void testParts(void) {
    PartView *view = showPanel();
    expect(150, 20, panel, "to what is drawn");
    expect(150, 120, below, "through what is not drawn");
    view->faintAlpha = 0.001; // 0 in the backing
    [view setNeedsDisplay: YES];
    waitFor(0, 0.4);
    expect(150, 180, below, "through an alpha of 0.001");
    view->faintAlpha = 0.01;
    [view setNeedsDisplay: YES];
    waitFor(0, 0.4);
    expect(150, 180, panel, "to an alpha of 0.01");
    view->height = 100;
    [view setNeedsDisplay: YES];
    waitFor(0, 0.4);
    expect(150, 80, panel, "to what is drawn later");
    view->height = 40;
    [view setNeedsDisplay: YES];
    waitFor(0, 0.4);
    expect(150, 80, below, "through what is not drawn any more");
    [panel setAlphaValue: 0.02];
    waitFor(0, 0.4);
    expect(150, 20, panel, "to what is drawn in a window with a low alpha value");
    [panel setAlphaValue: 1];

    // A new size: what is drawn at the right edge is found, and what is empty is not.
    [panel setFrame: NSMakeRect(300, 360, 420, 240) display: YES];
    waitFor(0, 0.7);
    expect(400, 20, panel, "to what is drawn after a new size");
    expect(400, 120, below, "through what is not drawn after a new size");

    // A drag belongs to the window it began in.
    ask("PRESS", 150, 20);
    NSEvent *down = waitFor(NSEventMaskLeftMouseDown, 4);
    ask("MOVE", 150, 120);
    NSEvent *dragged = waitFor(NSEventMaskLeftMouseDragged, 4);
    ask("RELEASE", 0, 0);
    NSEvent *up = waitFor(NSEventMaskLeftMouseUp, 4);
    CHECK([down window] == panel && [dragged window] == panel && [up window] == panel, "%s: a drag goes on over what is not drawn", kind);

    // What is visible takes the press soon after each new size.
    int hits = 0;
    for (int i = 0; i < 20; i++) {
        CGFloat width = i % 2 ? 420 : 520;
        [panel setFrame: NSMakeRect(300, 360, width, 240) display: YES];
        waitFor(0, 0.2);
        ask("CLICK", width - 10, 20);
        if ([waitFor(NSEventMaskLeftMouseDown, 2) window] == panel)
            hits++;
        else
            printf("missed at size %d, the lookup %s the window\n", i, found(width - 10, 20) == [panel windowNumber] ? "finds" : "does not find");
    }
    CHECK(hits == 20, "%s: a press at the new edge hits after a new size, %d of 20 times", kind, hits);

    // It gets a new surface when it is shown again.
    [panel orderOut: nil];
    waitFor(0, 0.4);
    [panel orderFrontRegardless];
    waitFor(0, 0.7);
    expect(150, 20, panel, "to what is drawn when shown again");
    expect(150, 120, below, "through what is not drawn when shown again");

    [panel setIgnoresMouseEvents: NO];
    waitFor(0, 0.4);
    expect(150, 120, panel, "to all of a window that was told not to ignore the mouse");
    [panel setIgnoresMouseEvents: YES];
    waitFor(0, 0.4);
    expect(150, 20, below, "through all of a window that ignores the mouse");
    [panel close];
    waitFor(0, 0.3);

    showPanel();
    [panel setOpaque: YES];
    waitFor(0, 0.4);
    expect(150, 120, panel, "to all of an opaque window");
    [panel setOpaque: NO];
    waitFor(0, 0.7);
    expect(150, 120, below, "through what is not drawn when it is not opaque any more");
    [panel close];
    waitFor(0, 0.3);

    // The list can have the lower window first, and then the lookup never comes to the panel: ask without that window.
    [below orderOut: nil];
    showPanel();
    CHECK(found(150, 20) == [panel windowNumber], "%s: the lookup names a window alone where it draws", kind);
    CHECK(found(150, 120) != [panel windowNumber], "%s: the lookup passes over a window alone where it does not draw", kind);
    [panel setIgnoresMouseEvents: NO];
    waitFor(0, 0.4);
    CHECK(found(150, 120) == [panel windowNumber], "%s: the lookup names all of a window alone that was told not to ignore the mouse", kind);
    [panel setIgnoresMouseEvents: YES];
    waitFor(0, 0.4);
    CHECK(found(150, 20) != [panel windowNumber], "%s: the lookup passes over a window alone that ignores the mouse", kind);
    [panel close];
    [below orderFrontRegardless];
    waitFor(0, 0.7);
}

static CGFloat lastHeight;
static atomic_bool called;

static void *drawSome(void *view) {
    @autoreleasepool {
        for (int frames = 1 + random() % 4; frames > 0; frames--) {
            ((PartView *) view)->height = frames > 1 ? 1 + random() % 200 : lastHeight;
            [(PartView *) view display];
            usleep(random() % 12000);
        }
    }
    return NULL;
}

// Another thread displays the view a few times and stops: what counts is its last frame.
static void testOtherThread(void) {
    PartView *view = showPanel();
    int drawn = 0, clear = 0;
    enum { rounds = 30 };
    for (int i = 0; i < rounds; i++) {
        lastHeight = i % 2 ? 40 : 120;
        pthread_t thread;
        pthread_create(&thread, NULL, drawSome, view);
        waitFor(0, 0.4);
        pthread_join(thread, NULL);
        waitFor(0, 0.1);
        drawn += found(150, lastHeight - 10) == [panel windowNumber];
        clear += found(150, lastHeight + 10) == [below windowNumber];
    }
    CHECK(drawn == rounds, "%s: after frames of another thread the window is found where the last one draws, %d of %d times", kind, drawn, rounds);
    CHECK(clear == rounds, "%s: and the one below where it does not, %d of %d times", kind, clear, rounds);
    [panel close];
}

static double processorTime(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

enum { ignores, ignoresNot, opaque, opaqueNot, calls };

// Changes how the window takes the mouse many times; the argument is the last call.
static void *callSome(void *last) {
    @autoreleasepool {
        for (int i = 0; i < 100; i++) {
            [panel setOpaque: YES];
            usleep(random() % 200);
            [panel setOpaque: NO];
            usleep(random() % 200);
        }
        // From the first of these calls on, only they count.
        for (int i = random() % 8; i > 0 && (intptr_t) last <= ignoresNot; i--)
            [panel setIgnoresMouseEvents: i % 2 == (intptr_t) last];
        switch ((intptr_t) last) {
        case ignores: [panel setIgnoresMouseEvents: YES]; break;
        case ignoresNot: [panel setIgnoresMouseEvents: NO]; break;
        case opaque: [panel setOpaque: YES]; break;
        }
        atomic_store(&called, YES);
    }
    return NULL;
}

// Another thread says how the window takes the mouse while the main thread draws: what counts is the last call.
static void testCallsOfOtherThread(void) {
    enum { rounds = 16 };
    int presses = 0, lookups = 0;
    for (int i = 0; i < rounds; i++) {
        PartView *view = makePanel();
        waitFor(0, 0.4);
        pthread_t thread;
        atomic_store(&called, NO);
        pthread_create(&thread, NULL, callSome, (void *) (intptr_t) (i % calls));
        while (!atomic_load(&called)) {
            view->height = 30 + random() % 20;
            [view display];
            waitFor(0, 0.001);
        }
        pthread_join(thread, NULL);
        waitFor(0, 0.4);
        NSWindow *drawn = i % calls == ignores ? below : panel;
        NSWindow *empty = i % calls == ignores || i % calls == opaqueNot ? below : panel;
        BOOL found20 = found(150, 20) == [drawn windowNumber], found120 = found(150, 120) == [empty windowNumber];
        ask("CLICK", 150, 20);
        BOOL pressed20 = [waitFor(NSEventMaskLeftMouseDown, 2) window] == drawn;
        ask("CLICK", 150, 120);
        BOOL pressed120 = [waitFor(NSEventMaskLeftMouseDown, 2) window] == empty;
        if (!found20 || !found120 || !pressed20 || !pressed120)
            printf("round %d, last call %d: lookups %d %d, presses %d %d\n", i, i % calls, found20, found120, pressed20, pressed120);
        presses += pressed20 && pressed120;
        lookups += found20 && found120;
        [panel close];
        waitFor(0, 0.1);
    }
    CHECK(presses == rounds, "%s: presses go where the last call of another thread says, %d of %d times", kind, presses, rounds);
    CHECK(lookups == rounds, "%s: and the lookup, %d of %d times", kind, lookups, rounds);
    waitFor(0, 0.5);
    double before = processorTime();
    waitFor(0, 1);
    double used = processorTime() - before;
    CHECK(used < 0.05, "%s: the closed windows draw nothing any more, %.0f ms of processor time in a second", kind, used * 1000);
}

static void testChild(void) {
    showPanel();
    NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(100, 60, 80, 60)] autorelease];
    [child setWantsLayer: YES];
    [[child layer] setBackgroundColor: CGColorGetConstantColor(kCGColorBlack)];
    [[panel contentView] addSubview: child];
    waitFor(0, 0.7);
    expect(140, 110, panel, "to a view with a layer");
    expect(60, 110, below, "through what is beside a view with a layer");
    [child setFrameOrigin: NSMakePoint(20, 60)];
    waitFor(0, 0.7);
    expect(60, 110, panel, "to a view with a layer at its new place");
    expect(140, 110, below, "through where a view with a layer was");
    [child removeFromSuperview];
    waitFor(0, 0.7);
    expect(60, 110, below, "through where a view with a layer was removed");
    [panel close];
    waitFor(0, 0.3);
}

static void testAnimation(void) {
    PartView *view = showPanel();
    CALayer *box = [CALayer layer];
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    [box setFrame: CGRectMake(0, 60, 80, 60)];
    [box setBackgroundColor: CGColorGetConstantColor(kCGColorBlack)];
    [[view layer] addSublayer: box];
    [CATransaction commit];
    waitFor(0, 0.5);

    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath: @"position.x"];
    [move setFromValue: [NSNumber numberWithDouble: 40]];
    [move setToValue: [NSNumber numberWithDouble: 260]];
    // Without a GPU it can take a tenth of a second and two frames until the window takes the mouse at the new place.
    [move setDuration: 3];
    [move setAutoreverses: YES];
    [move setRepeatCount: 1000];
    [box addAnimation: move forKey: @"move"];
    waitFor(0, 0.3);
    int hits = 0, lost = 0, lookups = 0;
    srandom(1);
    for (int i = 0; i < 1000; i++) {
        // The box goes on until the press arrives, and takes the mouse a little later: 10 points at its sides are left out.
        CGPoint middle = [(CALayer *) [box presentationLayer] position];
        CGFloat x = middle.x - 30 + random() % 61, y = 62 + random() % 57;
        lookups += found(x, y) == [panel windowNumber];
        ask("CLICK", x, y);
        NSEvent *event = waitFor(NSEventMaskLeftMouseDown, 2);
        hits += event != nil && [event window] == panel;
        lost += event == nil;
    }
    CHECK(hits == 1000, "a press on a box that moves hits the window, %d of 1000 times (%d did not arrive)", hits, lost);
    CHECK(lookups == 1000, "the lookup finds the window there, %d of 1000 times", lookups);

    // The last frame of an animation is the one that counts then.
    [box removeAnimationForKey: @"move"];
    [CATransaction begin];
    [CATransaction setAnimationDuration: 0.3];
    [box setFrame: CGRectMake(220, 60, 80, 60)];
    [CATransaction commit];
    waitFor(0, 0.8);
    kind = "after an animation";
    expect(260, 90, panel, "to where the box came to rest");
    expect(150, 90, below, "through where it went past");
    expect(40, 90, below, "through where it came from");

    // A change does not wait until the next value of an animation that jumps from one to the other.
    CAKeyframeAnimation *jumps = [CAKeyframeAnimation animationWithKeyPath: @"opacity"];
    [jumps setValues: [NSArray arrayWithObjects: [NSNumber numberWithInt: 1], [NSNumber numberWithDouble: 0.5], nil]];
    [jumps setKeyTimes: [NSArray arrayWithObjects: [NSNumber numberWithInt: 0], [NSNumber numberWithDouble: 0.5], [NSNumber numberWithInt: 1], nil]];
    [jumps setCalculationMode: kCAAnimationDiscrete];
    [jumps setDuration: 60];
    [jumps setRepeatCount: 1000];
    [box addAnimation: jumps forKey: @"jumps"];
    waitFor(0, 0.8);
    kind = "between two values of an animation that jumps";
    for (int i = 0; i < 2; i++) {
        CGFloat to = i == 0 ? 20 : 220, from = i == 0 ? 220 : 20;
        [CATransaction begin];
        [CATransaction setDisableActions: YES];
        [box setFrame: CGRectMake(to, 60, 80, 60)];
        [CATransaction commit];
        waitFor(0, 0.8);
        expect(to + 40, 90, panel, "to where the box was put");
        expect(from + 40, 90, below, "through where it was");
    }
    [panel close];
}

int main(void) {
    [[NSAutoreleasePool alloc] init];
    setvbuf(stdout, NULL, _IOLBF, 0);
    alarm(170);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    [NSApp finishLaunching];
    below = [[NSWindow alloc] initWithContentRect: NSInsetRect([[NSScreen mainScreen] frame], 60, 80)
                                        styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered
                                            defer: NO];
    [below orderFrontRegardless];
    waitFor(0, 0.7);
    printf("scale %g\n", [below backingScaleFactor]);
    testParts();
    testChild();
    testOtherThread();
    testCallsOfOtherThread();
    layers = YES;
    kind = "layers";
    testParts();
    testOtherThread();
    testCallsOfOtherThread();
    testAnimation();
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
