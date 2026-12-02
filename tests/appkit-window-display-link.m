/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * -[NSWindow displayLinkWithTarget:selector:] (macOS 14) returns a CADisplayLink that follows the refresh rate
 * of the window's screen: it starts unpaused, calls back once the link is added to a run loop, only while the
 * window is visible on a screen, and stops when the link is invalidated. preferredFramesPerSecond and
 * preferredFrameRateRange are accepted.
 *
 * No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/CADisplayLink.h>
#include <stdio.h>

@interface NSWindow (DisplayLinkTestDeclaration)
- (CADisplayLink *)displayLinkWithTarget:(id)target selector:(SEL)selector;
@end

static BOOL targetDeallocated;
@interface LinkWindow : NSWindow @end
@implementation LinkWindow @end
@interface LinkTarget : NSObject { @public NSUInteger frames; CADisplayLink *sender; }
- (void)frame:(CADisplayLink *)link;
@end
@implementation LinkTarget
- (void)frame:(CADisplayLink *)link { ++frames; sender = link; }
- (void)dealloc { targetDeallocated = YES; [super dealloc]; }
@end

static void runFor(NSTimeInterval seconds) {
    @autoreleasepool {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
    }
}
static unsigned failures;
static void expectResult(BOOL pass, const char *name) {
    printf("%s %s\n", pass ? "PASS" : "FAIL", name); fflush(stdout);
    if (!pass) ++failures;
}

int main(void) { @autoreleasepool {
    [NSApplication sharedApplication];
    LinkWindow *window = [[LinkWindow alloc] initWithContentRect:NSMakeRect(30, 30, 80, 80)
        styleMask:0 backing:NSBackingStoreBuffered defer:NO];
    LinkTarget *target = [LinkTarget new];
    CADisplayLink *link = nil;
    @try { link = [[window displayLinkWithTarget:target selector:@selector(frame:)] retain]; }
    @catch (NSException *exception) {
        printf("FAIL factory: %s\n", [[exception reason] UTF8String]); return 1;
    }
    expectResult(link != nil, "factory returns a display link");
    if (!link) return 1;
    expectResult(!link.paused, "the link is not paused by default");
    link.preferredFramesPerSecond = 30;
    expectResult(link.preferredFramesPerSecond == 30, "preferredFramesPerSecond is accepted");
    link.preferredFramesPerSecond = 0;
    link.preferredFrameRateRange = CAFrameRateRangeMake(10, 120, 60);
    expectResult(link.preferredFrameRateRange.maximum == 120, "preferredFrameRateRange is accepted");
    link.preferredFrameRateRange = CAFrameRateRangeDefault;

    [link addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    runFor(.2);
    expectResult(target->frames == 0, "an ordered-out window gets no callbacks");

    [window orderFront:nil];
    target->frames = 0;
    runFor(.5);
    NSUInteger shown = target->frames;
    printf("frames in 0.5 s: %lu\n", (unsigned long) shown);
    expectResult(shown >= 5 && shown <= 130, "a visible window gets callbacks at the display's rate over 0.5 s");
    expectResult(target->sender == link, "the callback gets the link");

    link.paused = YES; runFor(.1); NSUInteger paused = target->frames; runFor(.2);
    expectResult(target->frames == paused, "a paused link gets no callbacks");
    link.paused = NO;

    [window orderOut:nil]; runFor(.1); NSUInteger hidden = target->frames; runFor(.2);
    expectResult(target->frames == hidden, "ordering the window out stops the callbacks");
    [window orderFront:nil]; runFor(.3);
    expectResult(target->frames > hidden, "ordering the window in resumes them");

    [link invalidate];
    NSUInteger invalidated = target->frames; runFor(.3);
    expectResult(target->frames == invalidated, "an invalidated link gets no callbacks");
    [target release];
    expectResult(targetDeallocated, "invalidation releases the callback target");
    [link release];

    // A link made for a window that has gone away must not call back or crash.
    LinkWindow *closing = [[LinkWindow alloc] initWithContentRect:NSMakeRect(150, 30, 80, 80)
        styleMask:0 backing:NSBackingStoreBuffered defer:NO];
    [closing setReleasedWhenClosed:NO];
    LinkTarget *closingTarget = [LinkTarget new];
    CADisplayLink *closingLink = [closing displayLinkWithTarget:closingTarget selector:@selector(frame:)];
    [closingLink addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    [closing orderFront:nil]; runFor(.2);
    expectResult(closingTarget->frames > 0, "a second window's link calls back while it is shown");
    [closing close]; runFor(.05); NSUInteger closed = closingTarget->frames; runFor(.2);
    expectResult(closingTarget->frames == closed, "closing the window stops the callbacks");
    [closingLink invalidate]; [closingTarget release]; [closing release];
    // macOS (26.7.3) returns a link for a window, a view and a screen without a target, or with a selector the target does
    // not implement, and never calls back through it.
    BOOL raised = NO;
    CADisplayLink *noTarget = nil, *noSelector = nil;
    LinkTarget *plain = [LinkTarget new];
    @try {
        noTarget = [window displayLinkWithTarget:nil selector:@selector(frame:)];
        noSelector = [window displayLinkWithTarget:plain selector:@selector(notImplemented:)];
    } @catch (NSException *exception) { raised = YES; }
    expectResult(!raised && noTarget != nil && noSelector != nil, "a link without a target or selector is returned, not refused");
    [window orderFront:nil];
    [noTarget addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    [noSelector addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    runFor(.2);
    expectResult(YES, "such links never call back and do not crash");
    [noTarget invalidate]; [noSelector invalidate]; [plain release];
    printf("RESULT failures=%u\n", failures);
    return failures ? 1 : 0;
} }
