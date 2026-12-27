// Copyright (C) 2026 Darling contributors
//
// -[NSScreen displayLinkWithTarget:selector:] (macOS 14) returns a CADisplayLink in sync with the screen: it is not
// paused, calls back once it is in a run loop, without any window, and stops when paused or invalidated. A link made
// without a target, or with a selector the target does not implement, is returned (macOS 26.7.3) and never calls back.
//
// A Mac whose displays are asleep sends no callbacks; the checks that count them are skipped with "noframes".
//
// No ARC. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#import <QuartzCore/CADisplayLink.h>
#include <stdio.h>
#include <string.h>

@interface NSScreen (DisplayLinkTestDeclaration)
- (CADisplayLink *) displayLinkWithTarget: (id) target selector: (SEL) selector;
@end

static BOOL targetDeallocated;
@interface LinkTarget : NSObject { @public NSUInteger frames; CADisplayLink *sender; }
- (void) frame: (CADisplayLink *) link;
@end
@implementation LinkTarget
- (void) frame: (CADisplayLink *) link { ++frames; sender = link; }
- (void) dealloc { targetDeallocated = YES; [super dealloc]; }
@end

static void runFor(NSTimeInterval seconds) {
    @autoreleasepool {
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
    }
}

static unsigned failures;
static void expectResult(BOOL pass, const char *name) {
    printf("%s %s\n", pass ? "PASS" : "FAIL", name);
    fflush(stdout);
    if (!pass)
        ++failures;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        BOOL frames = argc < 2 || strcmp(argv[1], "noframes") != 0;
        NSScreen *screen = [[NSScreen screens] firstObject];
        if (screen == nil || ![screen respondsToSelector: @selector(displayLinkWithTarget:selector:)]) {
            printf("FAIL %s\n", screen == nil ? "no screen" : "NSScreen has no displayLinkWithTarget:selector:");
            return 1;
        }
        LinkTarget *target = [LinkTarget new];
        CADisplayLink *link = [[screen displayLinkWithTarget: target selector: @selector(frame:)] retain];
        expectResult([link isKindOfClass: [CADisplayLink class]] && !link.paused, "a link that is not paused");
        runFor(.1);
        expectResult(target->frames == 0, "no callbacks outside a run loop");

        [link addToRunLoop: [NSRunLoop currentRunLoop] forMode: NSDefaultRunLoopMode];
        if (frames) {
            NSInteger rate = [screen maximumFramesPerSecond];
            runFor(1);
            printf("%lu frames in 1 s, the screen refreshes at %ld Hz\n", (unsigned long) target->frames, (long) rate);
            expectResult(target->frames > rate / 4 && target->frames <= rate + 2, "callbacks at the screen's rate");
            expectResult(target->sender == link, "the callback gets the link");
        }
        link.paused = YES;
        runFor(.1);
        NSUInteger before = target->frames;
        runFor(.2);
        expectResult(target->frames == before, "a paused link does not call back");
        link.paused = NO;
        runFor(.3);
        if (frames)
            expectResult(target->frames > before, "a resumed link does");

        [link invalidate];
        before = target->frames;
        runFor(.2);
        expectResult(target->frames == before, "an invalidated link does not");
        [link release];
        [target release];
        expectResult(targetDeallocated, "the target is released");

        CADisplayLink *noTarget = [screen displayLinkWithTarget: nil selector: @selector(frame:)];
        CADisplayLink *noSelector = [screen displayLinkWithTarget: screen selector: @selector(notImplemented:)];
        expectResult(noTarget != nil && noSelector != nil, "a link without a target or method");
        [noTarget addToRunLoop: [NSRunLoop currentRunLoop] forMode: NSDefaultRunLoopMode];
        [noSelector addToRunLoop: [NSRunLoop currentRunLoop] forMode: NSDefaultRunLoopMode];
        runFor(.2);
        [noTarget invalidate];
        [noSelector invalidate];
    }
    printf("RESULT failures=%u\n", failures);
    return failures ? 1 : 0;
}
