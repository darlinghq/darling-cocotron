#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int gFailures = 0;

static void check(int cond, const char *desc) {
    if (cond) {
        printf("PASS: %s\n", desc);
    } else {
        printf("FAIL: %s\n", desc);
        gFailures++;
    }
}

@interface ThreadedAnimDelegate : NSObject {
@public
    BOOL allowStart;
    BOOL stopAtMark;
    BOOL observedAnimatingInMark;
    int didEndCount;
    int markCount;
    int markOffMainCount;
    BOOL endWasOffMain;
    int noteCount;
}
@end

@implementation ThreadedAnimDelegate

- (id) init {
    if ((self = [super init]) != nil) {
        allowStart = YES;
    }
    return self;
}

- (BOOL) animationShouldStart: (NSAnimation *) animation {
    return allowStart;
}

- (void) animation: (NSAnimation *) animation didReachProgressMark: (NSAnimationProgress) progress {
    BOOL isAnim = [animation isAnimating];
    @synchronized (self) {
        markCount++;
        if (isAnim)
            observedAnimatingInMark = YES;
        if (![NSThread isMainThread])
            markOffMainCount++;
    }
    if (stopAtMark)
        [animation stopAnimation];
}

- (void) animationDidEnd: (NSAnimation *) animation {
    @synchronized (self) {
        didEndCount++;
        if (![NSThread isMainThread])
            endWasOffMain = YES;
    }
}

- (void) onProgressMarkNote: (NSNotification *) note {
    @synchronized (self) {
        noteCount++;
    }
}

- (int) endCount {
    @synchronized (self) {
        return didEndCount;
    }
}

- (int) marks {
    @synchronized (self) {
        return markCount;
    }
}

- (int) marksOffMain {
    @synchronized (self) {
        return markOffMainCount;
    }
}

- (BOOL) endOffMain {
    @synchronized (self) {
        return endWasOffMain;
    }
}

- (int) notes {
    @synchronized (self) {
        return noteCount;
    }
}

- (BOOL) sawAnimatingInMark {
    @synchronized (self) {
        return observedAnimatingInMark;
    }
}

@end

@interface TickCountingAnimation : NSAnimation {
@public
    int tickCount;
    float minProgressSeen;
}
@end

@implementation TickCountingAnimation
- (id) initWithDuration: (NSTimeInterval) duration animationCurve: (NSAnimationCurve) curve {
    if ((self = [super initWithDuration: duration animationCurve: curve]) != nil) {
        minProgressSeen = 2.0f;
    }
    return self;
}
- (void) setCurrentProgress: (NSAnimationProgress) progress {
    @synchronized (self) {
        tickCount++;
        if (progress < minProgressSeen)
            minProgressSeen = progress;
    }
    [super setCurrentProgress: progress];
}
- (int) ticks {
    @synchronized (self) {
        return tickCount;
    }
}
- (float) minProgress {
    @synchronized (self) {
        return minProgressSeen;
    }
}
@end

static BOOL waitForCompletion(NSAnimation *anim, ThreadedAnimDelegate *del, int maxMs) {
    for (int i = 0; i < maxMs / 10; i++) {
        if (![anim isAnimating] && [del endCount] > 0)
            return YES;
        usleep(10000);
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

        // 1. Non-blocking threaded animation completes off-main without pumping main run loop.
        NSAnimation *anim = [[[NSAnimation alloc] initWithDuration: 0.25
                                                    animationCurve: NSAnimationLinear] autorelease];
        [anim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [anim setFrameRate: 60.0f];
        [anim addProgressMark: 0.25f];
        [anim addProgressMark: 0.50f];
        [anim addProgressMark: 0.75f];
        ThreadedAnimDelegate *del = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [anim setDelegate: del];
        [nc addObserver: del selector: @selector(onProgressMarkNote:)
                   name: NSAnimationProgressMarkNotification object: anim];

        NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
        [anim startAnimation];
        NSTimeInterval startElapsed = [NSDate timeIntervalSinceReferenceDate] - t0;
        check(startElapsed < 0.05, "startAnimation returns immediately for threaded mode");
        check([anim isAnimating], "isAnimating is YES immediately after startAnimation");

        BOOL finished = waitForCompletion(anim, del, 2000);
        check(finished, "threaded animation completes while main thread sleeps");
        check(![anim isAnimating], "isAnimating is NO after completion");
        check([anim currentProgress] == 1.0f, "currentProgress reaches 1.0");
        check([del endCount] == 1, "animationDidEnd: called exactly once");
        check([del endOffMain], "animationDidEnd: called on non-main thread");
        check([del marks] == 3, "all 3 progress marks fired");
        check([del marksOffMain] == 3, "all 3 progress marks fired on non-main thread");
        check([del notes] == 3, "all 3 progress mark notifications posted");
        [nc removeObserver: del];

        // 2. Early stopAnimation cancels the threaded run without calling animationDidEnd:.
        NSAnimation *cancelAnim = [[[NSAnimation alloc] initWithDuration: 0.6
                                                          animationCurve: NSAnimationLinear] autorelease];
        [cancelAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [cancelAnim setFrameRate: 60.0f];
        ThreadedAnimDelegate *cancelDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [cancelAnim setDelegate: cancelDel];
        [cancelAnim startAnimation];
        usleep(120000);
        [cancelAnim stopAnimation];
        check(![cancelAnim isAnimating], "isAnimating is NO immediately after stopAnimation");
        NSAnimationProgress stoppedProgress = [cancelAnim currentProgress];
        check(stoppedProgress > 0.0f && stoppedProgress < 1.0f, "early stopAnimation leaves 0 < progress < 1.0");
        usleep(180000);
        check([cancelDel endCount] == 0, "stopped threaded animation does not call animationDidEnd:");
        check([cancelAnim currentProgress] == stoppedProgress,
              "stopped threaded animation does not advance progress after stop");

        // 3. Rapid stop + restart stress loop does not let stale threads kill the final run.
        NSAnimation *restartAnim = [[[NSAnimation alloc] initWithDuration: 0.2
                                                           animationCurve: NSAnimationLinear] autorelease];
        [restartAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [restartAnim setFrameRate: 60.0f];
        ThreadedAnimDelegate *restartDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [restartAnim setDelegate: restartDel];
        for (int i = 0; i < 20; i++) {
            [restartAnim startAnimation];
            usleep(2000);
            [restartAnim stopAnimation];
            [restartAnim setCurrentProgress: 0.0f];
        }
        [restartAnim startAnimation];
        BOOL restartDone = waitForCompletion(restartAnim, restartDel, 2000);
        check(restartDone, "stress stop+restart final threaded run completes cleanly");
        check([restartAnim currentProgress] == 1.0f, "restarted animation reaches 1.0");
        check([restartDel endCount] == 1, "restarted animation calls animationDidEnd: once");

        // 4. Zero-duration threaded animation completes cleanly and fires 0.0 and 1.0 marks.
        NSAnimation *zeroAnim = [[[NSAnimation alloc] initWithDuration: 0.0
                                                        animationCurve: NSAnimationLinear] autorelease];
        [zeroAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [zeroAnim addProgressMark: 0.0f];
        [zeroAnim addProgressMark: 1.0f];
        ThreadedAnimDelegate *zeroDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [zeroAnim setDelegate: zeroDel];
        [zeroAnim startAnimation];
        BOOL zeroDone = waitForCompletion(zeroAnim, zeroDel, 1000);
        check(zeroDone, "zero-duration threaded animation completes");
        check([zeroAnim currentProgress] == 1.0f, "zero-duration animation reaches 1.0");
        check([zeroDel endCount] == 1, "zero-duration animation calls animationDidEnd: once");
        check([zeroDel marks] == 2, "zero-duration animation fires 0.0 and 1.0 marks");

        // 5. NaN and negative durations complete immediately without busy-looping.
        NSAnimation *nanAnim = [[[NSAnimation alloc] initWithDuration: NAN
                                                       animationCurve: NSAnimationLinear] autorelease];
        [nanAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        ThreadedAnimDelegate *nanDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [nanAnim setDelegate: nanDel];
        [nanAnim startAnimation];
        check(waitForCompletion(nanAnim, nanDel, 1000) && [nanAnim currentProgress] == 1.0f,
              "NaN-duration threaded animation finishes immediately at 1.0");

        NSAnimation *negAnim = [[[NSAnimation alloc] initWithDuration: -0.5
                                                       animationCurve: NSAnimationLinear] autorelease];
        [negAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        ThreadedAnimDelegate *negDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [negAnim setDelegate: negDel];
        [negAnim startAnimation];
        check(waitForCompletion(negAnim, negDel, 1000) && [negAnim currentProgress] == 1.0f,
              "negative-duration threaded animation finishes immediately at 1.0");

        // 6. Low frameRate (10 fps over 0.3s) respects frame cadence instead of running at 50 Hz.
        TickCountingAnimation *fpsAnim = [[[TickCountingAnimation alloc] initWithDuration: 0.3
                                                                           animationCurve: NSAnimationLinear] autorelease];
        [fpsAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [fpsAnim setFrameRate: 10.0f];
        ThreadedAnimDelegate *fpsDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [fpsAnim setDelegate: fpsDel];
        [fpsAnim startAnimation];
        check(waitForCompletion(fpsAnim, fpsDel, 2000), "10 fps threaded animation completes");
        check([fpsAnim ticks] >= 2 && [fpsAnim ticks] <= 6,
              "10 fps threaded animation ticks near 10 Hz (not 50 Hz)");

        // 7. Non-zero initial progress advances forward without resetting to 0.
        TickCountingAnimation *midAnim = [[[TickCountingAnimation alloc] initWithDuration: 0.3
                                                                           animationCurve: NSAnimationLinear] autorelease];
        [midAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [midAnim setFrameRate: 60.0f];
        [midAnim setCurrentProgress: 0.5f];
        midAnim->tickCount = 0;
        midAnim->minProgressSeen = 2.0f;
        ThreadedAnimDelegate *midDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [midAnim setDelegate: midDel];
        [midAnim startAnimation];
        check(waitForCompletion(midAnim, midDel, 2000), "mid-start threaded animation completes");
        check([midAnim ticks] > 0 && [midAnim minProgress] >= 0.5f && [midAnim currentProgress] == 1.0f,
              "mid-start threaded animation never resets below initial 0.5");

        // 8. Delegate calling stopAnimation from progress mark callback stops cleanly without deadlock.
        NSAnimation *selfStop = [[[NSAnimation alloc] initWithDuration: 0.5
                                                        animationCurve: NSAnimationLinear] autorelease];
        [selfStop setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [selfStop setFrameRate: 60.0f];
        [selfStop addProgressMark: 0.2f];
        ThreadedAnimDelegate *selfStopDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        selfStopDel->stopAtMark = YES;
        [selfStop setDelegate: selfStopDel];
        [selfStop startAnimation];
        usleep(250000);
        check(![selfStop isAnimating] && [selfStopDel sawAnimatingInMark] && [selfStopDel endCount] == 0,
              "delegate stopAnimation inside mark callback stops cleanly without animationDidEnd:");

        // 9. Linked animation starts from threaded trigger animation.
        NSAnimation *trigger = [[[NSAnimation alloc] initWithDuration: 0.2
                                                       animationCurve: NSAnimationLinear] autorelease];
        [trigger setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [trigger setFrameRate: 60.0f];
        ThreadedAnimDelegate *trigDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [trigger setDelegate: trigDel];
        NSAnimation *linked = [[[NSAnimation alloc] initWithDuration: 0.15
                                                      animationCurve: NSAnimationLinear] autorelease];
        [linked setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        [linked setFrameRate: 60.0f];
        ThreadedAnimDelegate *linkDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        [linked setDelegate: linkDel];
        [linked startWhenAnimation: trigger reachesProgress: 0.5f];
        [trigger startAnimation];
        check(waitForCompletion(trigger, trigDel, 2000) && waitForCompletion(linked, linkDel, 2000),
              "linked threaded animation starts and completes");

        // 10. animationShouldStart: returning NO prevents start.
        NSAnimation *deniedAnim = [[[NSAnimation alloc] initWithDuration: 0.2
                                                          animationCurve: NSAnimationLinear] autorelease];
        [deniedAnim setAnimationBlockingMode: NSAnimationNonblockingThreaded];
        ThreadedAnimDelegate *deniedDel = [[[ThreadedAnimDelegate alloc] init] autorelease];
        deniedDel->allowStart = NO;
        [deniedAnim setDelegate: deniedDel];
        [deniedAnim startAnimation];
        check(![deniedAnim isAnimating], "animationShouldStart:NO prevents threaded start");
        usleep(80000);
        check([deniedDel endCount] == 0, "denied animation never calls animationDidEnd:");
    }

    if (gFailures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    printf("TOTAL FAILURES: %d\n", gFailures);
    return 1;
}
