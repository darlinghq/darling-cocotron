// A view that no constraint sizes (translatesAutoresizingMaskIntoConstraints = NO, nothing on its width or height) that an
// application lays out by hand at display time (-viewWillDraw sets its frame) does not keep the window laying out and
// displaying at every run loop wake.
//
// The layout pass used to answer 0 x 0 for the size nothing decides, and to count the application's frame as an input of
// the next pass, so every display cycle was followed by a layout pass that zeroed the size again and a display cycle in
// which the application set it again, with the main thread busy for as long as the window was open.
//
// The layout passes are counted by the intrinsic size reads of a view nothing else touches, made outside the window fit
// (a pass reads the intrinsic size of every view it lays out).
//
// Deliberately not macOS: after an application moves only the origin of a view no constraint places, macOS lays the superview
// out again (probe P30b on macOS 26.1, ui-dev/runs/p30b-flipped-position/p30b-out.txt lines 50-53: three origin moves, three
// more -layout calls), where step 4 below asserts that this engine does not. A same-frame set at every display cycle makes no
// further layout pass on macOS (lines 62-64), which is the part the steps here share.
//
// Build: clang -fobjc-arc -framework AppKit appkit-layout-sized-view-frame-settles.m
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)
#define CHECK_RECT(actual, expected) do { NSRect a_ = (actual), e_ = (expected); if (!NSEqualRects(a_, e_)) { \
    fprintf(stderr, "FAIL line %d: %g,%g,%g,%g expected %g,%g,%g,%g\n", __LINE__, a_.origin.x, a_.origin.y, a_.size.width, \
            a_.size.height, e_.origin.x, e_.origin.y, e_.size.width, e_.size.height); failures++; } } while (0)

static int fitDepth;
static long passReads, willDraws;

@interface Canary : NSView
@end
@implementation Canary
- (NSSize)intrinsicContentSize { if (fitDepth == 0) passReads++; return NSMakeSize(40, 18); }
@end

// A superview whose top edge is its origin edge: the height of a view in it that a top constraint places is the application's
// (probe P30b lines 26-30); in an unflipped superview macOS ends it at height 0 (line 2).
@interface FlippedBox : NSView
@end
@implementation FlippedBox
- (BOOL)isFlipped { return YES; }
@end

static const NSRect appFrame = {{40, 25}, {300, 150}};

// An application that lays its views out by hand when they are about to be drawn: it gives each view its size, and then
// its place, with two calls (the frame is back where it started when the call ends).
@interface Host : NSView {
    // Declared: the 32-bit runtime does not synthesize instance variables.
    NSArray<NSView *> *_handLaidOut;
}
@property(nonatomic, strong) NSArray<NSView *> *handLaidOut;
@end
@implementation Host
@synthesize handLaidOut = _handLaidOut;
- (void)viewWillDraw
{
    willDraws++;
    for (NSView *view in self.handLaidOut) {
        [view setFrame:NSMakeRect(0, 0, appFrame.size.width, appFrame.size.height)];
        [view setFrameOrigin:appFrame.origin];
    }
    [super viewWillDraw];
}
@end

static void countFits(void)
{
    Method method = class_getInstanceMethod([NSWindow class], NSSelectorFromString(@"_fitContentSizeToConstraints"));
    IMP original = method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^(NSWindow *window) {
        fitDepth++;
        ((void (*)(id, SEL))original)(window, NSSelectorFromString(@"_fitContentSizeToConstraints"));
        fitDepth--;
    }));
}

// One run loop wake (the display cycle runs at the end of it).
static void wake(void)
{
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.002];
    NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
    if (event != nil)
        [NSApp sendEvent:event];
}

static void settle(void)
{
    for (int i = 0; i < 100; i++)
        wake();
}

static NSLayoutConstraint *pin(NSLayoutAttribute attribute, NSView *view, NSView *other, CGFloat constant)
{
    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem:view attribute:attribute relatedBy:NSLayoutRelationEqual
                                                                     toItem:other attribute:attribute multiplier:1 constant:constant];
    [constraint setActive:YES];
    return constraint;
}

static NSLayoutConstraint *size(NSLayoutAttribute attribute, NSView *view, CGFloat constant)
{
    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem:view attribute:attribute relatedBy:NSLayoutRelationEqual
                                                                     toItem:nil attribute:NSLayoutAttributeNotAnAttribute
                                                                 multiplier:1 constant:constant];
    [constraint setActive:YES];
    return constraint;
}

static NSView *place(NSView *view, NSView *parent)
{
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [parent addSubview:view];
    return view;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        countFits();

        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 500, 400)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered defer:NO];
        [window setReleasedWhenClosed:NO];
        NSView *content = [window contentView];

        // The application's container, pinned to the content view, with the canary.
        Host *host = (Host *)place([[Host alloc] initWithFrame:NSZeroRect], content);
        pin(NSLayoutAttributeLeading, host, content, 0);
        pin(NSLayoutAttributeTrailing, host, content, 0);
        pin(NSLayoutAttributeTop, host, content, 0);
        pin(NSLayoutAttributeBottom, host, content, 0);
        Canary *canary = (Canary *)place([[Canary alloc] initWithFrame:NSZeroRect], host);
        pin(NSLayoutAttributeLeading, canary, host, 10);
        pin(NSLayoutAttributeTop, canary, host, 10);

        // Laid out by the application: one no constraint mentions, one with only a position.
        NSView *loose = place([[NSView alloc] initWithFrame:NSMakeRect(5, 6, 70, 80)], host);
        NSView *positioned = place([[NSView alloc] initWithFrame:NSMakeRect(5, 6, 70, 80)], host);
        pin(NSLayoutAttributeLeading, positioned, host, 40);
        host.handLaidOut = @[loose, positioned];

        // Not laid out by the application: a view no constraint sizes, and one whose size the constraints decide.
        NSView *untouched = place([[NSView alloc] initWithFrame:NSMakeRect(5, 300, 70, 80)], host);
        NSView *decided = place([[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)], host);
        pin(NSLayoutAttributeLeading, decided, host, 200);
        pin(NSLayoutAttributeTop, decided, host, 200);
        size(NSLayoutAttributeWidth, decided, 60);
        size(NSLayoutAttributeHeight, decided, 40);

        [window makeKeyAndOrderFront:nil];
        settle();

        // 1. The application's frames stay, and nothing is laid out or displayed again at every wake.
        passReads = 0;
        willDraws = 0;
        for (int i = 0; i < 200; i++)
            wake();
        fprintf(stderr, "200 idle wakes: layout pass reads %ld, -viewWillDraw calls %ld\n", passReads, willDraws);
        CHECK(passReads <= 1);
        CHECK(willDraws <= 2);
        CHECK_RECT([loose frame], appFrame);
        // x is pinned to the application's 40; nothing mentions y, the width or the height
        CHECK_RECT([positioned frame], appFrame);

        // 2. A size no constraint decides stays what the view had when layout runs for another reason; the origin was already so.
        [content setNeedsLayout:YES];
        settle();
        CHECK_RECT([untouched frame], NSMakeRect(5, 300, 70, 80));
        CHECK_RECT([loose frame], appFrame);

        // 3. A frame the application gives a view whose size the constraints decide is solved back when layout runs, also
        // when nothing else was marked dirty (the application's frame is no input the pass may skip).
        passReads = 0;
        [decided setFrame:NSMakeRect(7, 9, 20, 20)];
        [content layoutSubtreeIfNeeded];
        CHECK(passReads >= 1);
        CHECK([decided frame].size.width == 60);
        CHECK([decided frame].size.height == 40);
        CHECK([decided frame].origin.x == 200);
        settle();

        // 4. A move of a view no constraint places, by the application, is no reason to lay the window out again.
        passReads = 0;
        for (int i = 0; i < 20; i++) {
            [untouched setFrameOrigin:NSMakePoint(5 + i, 300 + i)];
            wake();
        }
        fprintf(stderr, "20 wakes with a moved unconstrained view: layout pass reads %ld\n", passReads);
        CHECK(passReads <= 1);
        CHECK_RECT([untouched frame], NSMakeRect(24, 319, 70, 80));

        // 5. A new size of such a view is laid out, and the subviews that constraints place in it stay where they are placed. The
        // container sits in a flipped box so that its height is the application's (an unflipped superview would have macOS
        // solve it to 0), and its subview is pinned to the container's bottom edge, the origin edge of an unflipped container: a
        // subview pinned to the other edge decides the container's height, which macOS solves to 0
        // (appkit-layout-underconstrained-subview-edge).
        NSView *box = place([[FlippedBox alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)], host);
        pin(NSLayoutAttributeLeading, box, host, 0);
        pin(NSLayoutAttributeTop, box, host, 0);
        size(NSLayoutAttributeWidth, box, 400);
        size(NSLayoutAttributeHeight, box, 400);
        NSView *container = place([[NSView alloc] initWithFrame:NSMakeRect(300, 20, 100, 150)], box);
        pin(NSLayoutAttributeLeading, container, box, 300);
        pin(NSLayoutAttributeTop, container, box, 20);
        NSView *child = place([[NSView alloc] initWithFrame:NSZeroRect], container);
        pin(NSLayoutAttributeLeading, child, container, 10);
        pin(NSLayoutAttributeBottom, child, container, -10);
        size(NSLayoutAttributeWidth, child, 20);
        size(NSLayoutAttributeHeight, child, 20);
        settle();
        CHECK_RECT([container frame], NSMakeRect(300, 20, 100, 150));
        CHECK_RECT([child frame], NSMakeRect(10, 10, 20, 20));
        [container setFrameSize:NSMakeSize(100, 200)];
        settle();
        CHECK_RECT([container frame], NSMakeRect(300, 20, 100, 200));
        CHECK_RECT([child frame], NSMakeRect(10, 10, 20, 20));

        [window orderOut:nil];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
