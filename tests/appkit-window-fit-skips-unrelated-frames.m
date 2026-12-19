// The fit of a window to its constraints is made again when something it reads changed, not at every run loop
// wake: a frame that a host sets on a view that layout sizes, and a change in another window, are no input of it.
// Each display cycle of a window used to compare one counter of the whole program with the one of its last fit, so
// such a frame in any window had every window's fit derive its constraints again at every wake, and a program that
// sets one in its layout code kept the main thread busy.
//
// A fit is counted by the intrinsic size reads of a view nothing else touches, made while the window's fit
// runs: the fit reads the intrinsic size of every view of the window when it derives its constraints.
//
// Build: clang -fobjc-arc -framework AppKit appkit-window-fit-skips-unrelated-frames.m
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static int fitDepth;
static long fitReads;

@interface Canary : NSView
@end
@implementation Canary
- (NSSize)intrinsicContentSize { if (fitDepth > 0) fitReads++; return NSMakeSize(40, 18); }
@end

// An intrinsic height that follows the width of the frame, with no invalidation (a label that wraps at the width layout gave it).
@interface FrameSized : NSView
@end
@implementation FrameSized
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, NSWidth([self frame]) / 2); }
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
    for (int i = 0; i < 150; i++)
        wake();
}

static NSWindow *makeWindow(NSRect frame)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect:frame
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered defer:NO];
    [window setReleasedWhenClosed:NO];
    return window;
}

static NSView *place(NSView *view, NSView *content)
{
    [view setTranslatesAutoresizingMaskIntoConstraints:NO];
    [content addSubview:view];
    return view;
}

static NSLayoutConstraint *pin(NSLayoutAttribute attribute, NSView *view, NSView *content, CGFloat constant)
{
    NSLayoutConstraint *constraint = [NSLayoutConstraint constraintWithItem:view attribute:attribute relatedBy:NSLayoutRelationEqual
                                                                     toItem:content attribute:attribute multiplier:1 constant:constant];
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

static CGFloat contentWidth(NSWindow *window) { return NSWidth([window contentRectForFrameRect:[window frame]]); }

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];
        countFits();

        // The window is as large as its content needs: the canary, a box of a fixed size that a host moves around, and a
        // view whose height follows its width.
        NSWindow *window = makeWindow(NSMakeRect(100, 100, 100, 100));
        NSView *content = [window contentView];
        Canary *canary = (Canary *)place([[Canary alloc] initWithFrame:NSZeroRect], content);
        pin(NSLayoutAttributeLeading, canary, content, 10);
        pin(NSLayoutAttributeTop, canary, content, 10);
        NSView *box = place([[NSView alloc] initWithFrame:NSZeroRect], content);
        pin(NSLayoutAttributeLeading, box, content, 10);
        pin(NSLayoutAttributeTop, box, content, 40);
        size(NSLayoutAttributeWidth, box, 50);
        size(NSLayoutAttributeHeight, box, 30);
        FrameSized *follower = (FrameSized *)place([[FrameSized alloc] initWithFrame:NSZeroRect], content);
        pin(NSLayoutAttributeLeading, follower, content, 10);
        pin(NSLayoutAttributeTop, follower, content, 80);
        size(NSLayoutAttributeWidth, follower, 60);
        NSLayoutConstraint *right = [NSLayoutConstraint constraintWithItem:content attribute:NSLayoutAttributeWidth
                                                                 relatedBy:NSLayoutRelationEqual toItem:nil
                                                                 attribute:NSLayoutAttributeNotAnAttribute multiplier:1 constant:300];
        [right setActive:YES];
        [window makeKeyAndOrderFront:nil];
        settle();
        CHECK(contentWidth(window) == 300);

        // A second window, whose frames are set by its host all the time.
        NSWindow *other = makeWindow(NSMakeRect(500, 100, 200, 100));
        NSView *otherBox = place([[NSView alloc] initWithFrame:NSZeroRect], [other contentView]);
        pin(NSLayoutAttributeLeading, otherBox, [other contentView], 0);
        pin(NSLayoutAttributeTop, otherBox, [other contentView], 0);
        size(NSLayoutAttributeWidth, otherBox, 40);
        size(NSLayoutAttributeHeight, otherBox, 40);
        NSView *plain = [[NSView alloc] initWithFrame:NSMakeRect(60, 60, 20, 20)];
        [[other contentView] addSubview:plain];
        [other makeKeyAndOrderFront:nil];
        settle();

        // 1. Nothing changes: at most one fit.
        fitReads = 0;
        for (int i = 0; i < 200; i++)
            wake();
        fprintf(stderr, "200 idle wakes: fit reads %ld\n", fitReads);
        CHECK(fitReads <= 1);

        // 2. A host sets the frame of a view that layout sizes at every wake (layout puts it back).
        fitReads = 0;
        for (int i = 0; i < 200; i++) {
            [box setFrame:NSMakeRect(10 + (i % 2) * 5, 40, 50, 30)];
            wake();
        }
        fprintf(stderr, "200 wakes with a host frame on a constraint-sized view: fit reads %ld\n", fitReads);
        CHECK(fitReads <= 1);
        // layout puts the box where its constraints place it, the host's last frame is not kept
        settle();
        CHECK(NSEqualRects([box frame], NSMakeRect(10, NSHeight([content bounds]) - 40 - 30, 50, 30)));

        // 3. Frames, constraints and flags change in another window at every wake.
        fitReads = 0;
        for (int i = 0; i < 200; i++) {
            [otherBox setFrame:NSMakeRect(i % 3, 0, 40, 40)];
            [plain setFrame:NSMakeRect(60 + i % 7, 60, 20, 20)];
            [otherBox setNeedsLayout:YES];
            wake();
        }
        fprintf(stderr, "200 wakes with changes in another window: fit reads %ld\n", fitReads);
        CHECK(fitReads <= 1);

        // 4. A change the fit reads is fitted: the constraint on the content width, a view with a frame given by
        // autoresizing, and a view that is added.
        fitReads = 0;
        [right setConstant:340];
        settle();
        CHECK(fitReads >= 1);
        CHECK(contentWidth(window) == 340);

        fitReads = 0;
        NSView *added = place([[NSView alloc] initWithFrame:NSZeroRect], content);
        pin(NSLayoutAttributeLeading, added, content, 10);
        pin(NSLayoutAttributeTop, added, content, 120);
        size(NSLayoutAttributeWidth, added, 40);
        size(NSLayoutAttributeHeight, added, 20);
        settle();
        CHECK(fitReads >= 1);

        fitReads = 0;
        NSView *autoSized = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        [box addSubview:autoSized];
        settle();
        fitReads = 0;
        [autoSized setFrame:NSMakeRect(0, 0, 20, 10)];
        settle();
        CHECK(fitReads >= 1);

        // A view with an autoresizing subview is read by the fit through its bounds: its frame is an input.
        fitReads = 0;
        [box setFrame:NSMakeRect(10, NSMinY([box frame]), 60, 30)];
        wake();
        CHECK(fitReads >= 1);
        settle();

        // The window's size is the target of the fit: it is fitted again after a resize (the content view's own frame is
        // no input that the gate may skip; this case guards that behaviour, not one exclusion in the gate).
        fitReads = 0;
        [window setContentSize:NSMakeSize(500, 260)];
        settle();
        CHECK(fitReads >= 1);
        CHECK(contentWidth(window) == 340);

        // A view that moves from one window into another is an input of the window it joins (advanced by -_setSuperview: and
        // by the end of -_setWindow:; each of the two alone covers this case).
        fitReads = 0;
        [plain removeFromSuperview];
        wake();
        long afterLeaving = fitReads;
        [content addSubview:plain];
        settle();
        CHECK(fitReads > afterLeaving);

        // 5. A view whose answer follows its frame, with no invalidation, is read again when a host sets its frame.
        fitReads = 0;
        [follower setFrame:NSMakeRect(10, 80, 100, 50)];
        settle();
        CHECK(fitReads >= 1);

        [window orderOut:nil];
        [other orderOut:nil];
    }
    if (failures == 0)
        printf("PASS\n");
    return failures ? 1 : 0;
}
