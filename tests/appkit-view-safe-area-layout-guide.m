// CFLAGS: -framework Foundation -framework AppKit
// -[NSView safeAreaLayoutGuide]: one NSLayoutGuide per view, made on first access, which layout keeps at the bounds
// inside the safe area insets, also when an ancestor's insets or bounds origin or the view's place change
// (observed on macOS 26.7.3).
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures, deallocated;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static void expectRect(NSRect got, NSRect want, const char *class, const char *what)
{
    expect(NSEqualRects(got, want), "%s %s: %s", class, what, [NSStringFromRect(got) UTF8String]);
}

@interface GuideView : NSView
@end
@implementation GuideView
- (void) dealloc { deallocated++; [super dealloc]; }
@end
@interface GuideFlippedView : GuideView
@end
@implementation GuideFlippedView
- (BOOL) isFlipped { return YES; }
@end

static void run(Class cls)
{
    const char *name = [NSStringFromClass(cls) UTF8String];
    BOOL flipped = cls == [GuideFlippedView class];
    NSView *v = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 100, 50)];
    expect(v.layoutGuides.count == 0 && v.constraints.count == 0, "%s has no guide or constraint before the first access", name);

    NSLayoutGuide *g = v.safeAreaLayoutGuide;
    expect([g class] == [NSLayoutGuide class] && g == v.safeAreaLayoutGuide, "%s returns the same NSLayoutGuide", name);
    expect(g.owningView == v && [g.identifier isEqualToString: @"NSViewSafeAreaLayoutGuide"], "%s guide owner and identifier", name);
    expect(v.layoutGuides.count == 1 && [v.layoutGuides containsObject: g] && v.constraints.count == 4,
           "%s holds one guide and four constraints", name);
    expect(v.needsLayout && v.needsUpdateConstraints, "%s needs layout and a constraint update", name);
    expectRect(g.frame, NSZeroRect, name, "before layout");
    [v layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(0, 0, 100, 50), name, "without insets");

    v.additionalSafeAreaInsets = NSEdgeInsetsMake(5, 10, 15, 20);
    [v layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(10, flipped ? 5 : 15, 70, 30), name, "with insets");
    [v setFrameSize: NSMakeSize(200, 80)];
    [v layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(10, flipped ? 5 : 15, 170, 60), name, "resized");

    NSView *s = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [v addSubview: s];
    [NSLayoutConstraint activateConstraints: @[[s.topAnchor constraintEqualToAnchor: g.topAnchor],
        [s.leadingAnchor constraintEqualToAnchor: g.leadingAnchor], [s.bottomAnchor constraintEqualToAnchor: g.bottomAnchor],
        [s.trailingAnchor constraintEqualToAnchor: g.trailingAnchor]]];
    expect(v.constraints.count == 8, "%s holds the constraints pinned to its guide", name);
    [v layoutSubtreeIfNeeded];
    expectRect(s.frame, NSMakeRect(10, flipped ? 5 : 15, 170, 60), name, "pinned subview");
    v.additionalSafeAreaInsets = NSEdgeInsetsMake(1, 2, 3, 4);
    [v layoutSubtreeIfNeeded];
    expectRect(s.frame, NSMakeRect(2, flipped ? 1 : 3, 194, 76), name, "pinned subview after an insets change");

    [v setBoundsOrigin: NSMakePoint(7, 9)];
    [v layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(2, flipped ? 1 : 3, 194, 76), name, "with a bounds origin");
    [v setBoundsOrigin: NSZeroPoint];

    NSView *child = [[[cls alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)] autorelease];
    [v addSubview: child];
    NSLayoutGuide *inner = child.safeAreaLayoutGuide;
    [v layoutSubtreeIfNeeded];
    expectRect(inner.frame, NSMakeRect(2, flipped ? 1 : 3, 194, 76), name, "child guide");
    v.additionalSafeAreaInsets = NSEdgeInsetsMake(11, 12, 13, 14);
    [v layoutSubtreeIfNeeded];
    expectRect(inner.frame, NSMakeRect(12, flipped ? 11 : 13, 174, 56), name, "child guide after its parent's insets change");
    child.frame = NSMakeRect(20, 20, 100, 40);
    [v layoutSubtreeIfNeeded];
    expectRect(inner.frame, NSMakeRect(0, 0, 100, 40), name, "child guide after the child moved inside");
    [v release];
}

@interface GuideAlignedView : NSView
@end
@implementation GuideAlignedView
- (NSEdgeInsets) alignmentRectInsets { return NSEdgeInsetsMake(3, 5, 7, 11); }
@end

static NSView *pinToSafeArea(NSView *host)
{
    NSView *s = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [host addSubview: s];
    NSLayoutGuide *g = host.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints: @[[s.topAnchor constraintEqualToAnchor: g.topAnchor],
        [s.leftAnchor constraintEqualToAnchor: g.leftAnchor], [s.bottomAnchor constraintEqualToAnchor: g.bottomAnchor],
        [s.rightAnchor constraintEqualToAnchor: g.rightAnchor]]];
    return s;
}

static void expectViewFirst(NSView *v)
{
    int found = 0;
    for (NSLayoutConstraint *c in v.constraints)
        if (c.firstItem == v && c.secondItem == v.safeAreaLayoutGuide && c.constant > 0 &&
            (c.firstAttribute == NSLayoutAttributeBottom || c.firstAttribute == NSLayoutAttributeRight))
            found++;
    expect(found == 2, "bottom and right are view-first with positive constants (%d of 2)", found);
}

// Zero size, insets wider than the view and alignment rects.
static void runSizes(void)
{
    NSView *z = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    z.additionalSafeAreaInsets = NSEdgeInsetsMake(10, 20, 30, 40);
    NSLayoutGuide *g = z.safeAreaLayoutGuide;
    [z layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(20, 30, -60, -40), "NSView", "guide of a zero view");
    expectRect(z.safeAreaRect, NSMakeRect(-10, 10, 0, 0), "NSView", "safe area rect of a zero view");

    NSView *w = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)] autorelease];
    w.additionalSafeAreaInsets = NSEdgeInsetsMake(0, 60, 0, 160);
    expectRect(w.safeAreaRect, NSMakeRect(50, 0, 0, 80), "NSView", "safe area rect with insets wider than the view");
    pinToSafeArea(w);
    [w layoutSubtreeIfNeeded];
    expectRect(w.safeAreaLayoutGuide.frame, NSMakeRect(60, 0, 0, 80), "NSView", "pinned guide wider insets");

    NSView *pz = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    pz.additionalSafeAreaInsets = NSEdgeInsetsMake(10, 20, 30, 40);
    NSView *ps = pinToSafeArea(pz);
    [pz layoutSubtreeIfNeeded];
    expectRect(pz.safeAreaLayoutGuide.frame, NSMakeRect(20, 30, 0, 0), "NSView", "pinned guide of a zero view");
    expectRect(ps.frame, NSMakeRect(20, 30, 0, 0), "NSView", "pinned subview of a zero view");
    expectViewFirst(pz);

    NSView *p = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSView *f = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    f.translatesAutoresizingMaskIntoConstraints = NO;
    [p addSubview: f];
    [NSLayoutConstraint activateConstraints: @[[f.leftAnchor constraintEqualToAnchor: p.leftAnchor],
        [f.topAnchor constraintEqualToAnchor: p.topAnchor]]];
    f.additionalSafeAreaInsets = NSEdgeInsetsMake(10, 20, 30, 40);
    g = f.safeAreaLayoutGuide;
    NSSize size = f.fittingSize;
    expect(NSEqualSizes(size, NSZeroSize), "fitting size of a floating view: %s", [NSStringFromSize(size) UTF8String]);
    [p layoutSubtreeIfNeeded];
    expectRect(f.frame, NSMakeRect(0, 200, 0, 0), "NSView", "floating view");
    expectRect(g.frame, NSMakeRect(20, 30, -60, -40), "NSView", "floating guide");
    NSView *s = pinToSafeArea(f);
    [p layoutSubtreeIfNeeded];
    expectRect(f.frame, NSMakeRect(0, 160, 60, 40), "NSView", "floating view with a pinned subview");
    expectRect(g.frame, NSMakeRect(20, 30, 0, 0), "NSView", "its guide");
    expectRect(s.frame, NSMakeRect(20, 30, 0, 0), "NSView", "its subview");

    NSView *a = [[[GuideAlignedView alloc] initWithFrame: NSMakeRect(20, 30, 100, 60)] autorelease];
    [p addSubview: a];
    g = a.safeAreaLayoutGuide;
    [p layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(5, 7, 84, 50), "aligned", "guide without insets");
    expectRect(a.safeAreaRect, NSMakeRect(0, 0, 100, 60), "aligned", "safe area rect without insets");
    a.additionalSafeAreaInsets = NSEdgeInsetsMake(10, 20, 15, 25);
    [p layoutSubtreeIfNeeded];
    expectRect(g.frame, NSMakeRect(25, 22, 39, 25), "aligned", "guide with insets");
    expectRect(a.safeAreaRect, NSMakeRect(20, 15, 55, 35), "aligned", "safe area rect with insets");
}

static void runOpenQuestions(void)
{
    NSView *f = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    f.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *s = [[[NSView alloc] initWithFrame: NSZeroRect] autorelease];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [f addSubview: s];
    NSLayoutGuide *g = f.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints: @[[s.topAnchor constraintEqualToAnchor: g.topAnchor],
        [s.leadingAnchor constraintEqualToAnchor: g.leadingAnchor], [s.bottomAnchor constraintEqualToAnchor: g.bottomAnchor],
        [s.trailingAnchor constraintEqualToAnchor: g.trailingAnchor], [s.widthAnchor constraintEqualToConstant: 40],
        [s.heightAnchor constraintEqualToConstant: 30]]];
    NSSize size = f.fittingSize;
    expect(NSEqualSizes(size, NSMakeSize(40, 30)), "fitting size without insets: %s", [NSStringFromSize(size) UTF8String]);
    f.additionalSafeAreaInsets = NSEdgeInsetsMake(5, 10, 15, 20);
    size = f.fittingSize;
    expect(NSEqualSizes(size, NSMakeSize(70, 50)), "fitting size right after an insets change: %s",
           [NSStringFromSize(size) UTF8String]);

    NSView *p = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)] autorelease];
    NSView *k = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 80)] autorelease];
    [p addSubview: k];
    p.additionalSafeAreaInsets = NSEdgeInsetsMake(10, 10, 10, 10);
    NSLayoutGuide *inner = k.safeAreaLayoutGuide;
    [p layoutSubtreeIfNeeded];
    expectRect(inner.frame, NSMakeRect(10, 10, 180, 60), "NSView", "child guide before a scroll");
    [p setBoundsOrigin: NSMakePoint(4, 6)];
    expect(!p.needsLayout, "a bounds origin change does not set needsLayout");
    [p layoutSubtreeIfNeeded];
    expectRect(inner.frame, NSMakeRect(10, 10, 184, 66), "NSView", "child guide after a bounds origin change");

    NSString *raised = nil;
    @try {
        [k removeLayoutGuide: inner];
    } @catch (NSException *e) {
        raised = e.name;
    }
    expect([raised isEqualToString: NSInternalInconsistencyException] && k.layoutGuides.count == 1 && inner.owningView == k,
           "removing the safe area guide raises and keeps it");
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
    }
    @autoreleasepool {
        run([GuideView class]);
    }
    expect(deallocated == 2, "views with a guide are deallocated (%d of 2)", deallocated);
    deallocated = 0;
    @autoreleasepool {
        run([GuideFlippedView class]);
    }
    expect(deallocated == 2, "flipped views with a guide are deallocated (%d of 2)", deallocated);
    @autoreleasepool {
        runOpenQuestions();
        runSizes();
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
