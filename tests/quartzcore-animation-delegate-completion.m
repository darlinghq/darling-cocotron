// Tests CAAnimation defaults, delegate lifecycle (animationDidStart: /
// animationDidStop:finished:), removedOnCompletion, speed/autoreverses,
// per-(layer, key) state isolation, mask recursion, and CATransaction
// completion block hold integration.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        failures++; \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fputc('\n', stderr); \
    } \
} while (0)

@interface AnimDelegateProbe : NSObject <CAAnimationDelegate> {
@public
    int _starts;
    int _stops;
    BOOL _lastFinished;
    CAAnimation *_lastAnim;
    BOOL *_deallocFlag;
}
@end

@implementation AnimDelegateProbe

- (void) dealloc {
    if (_deallocFlag != NULL)
        *_deallocFlag = YES;
    [super dealloc];
}

- (void) animationDidStart: (CAAnimation *) animation {
    _starts++;
    _lastAnim = animation;
}

- (void) animationDidStop: (CAAnimation *) animation finished: (BOOL) finished {
    _stops++;
    _lastFinished = finished;
    _lastAnim = animation;
}

@end

static void spinRunLoop(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0)
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                 beforeDate: until];
}

static void testDefaultsAndDealloc(void) {
    BOOL delegateDealloced = NO;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CAAnimation *a = [[CAAnimation alloc] init];
    CHECK([a isRemovedOnCompletion] == YES, "default isRemovedOnCompletion should be YES");
    CHECK(fabsf([a speed] - 1.0f) < 1e-6f, "default speed should be 1.0f (got %f)", [a speed]);

    AnimDelegateProbe *probe = [[AnimDelegateProbe alloc] init];
    probe->_deallocFlag = &delegateDealloced;
    [a setDelegate: probe];
    [a setFillMode: kCAFillModeForwards];
    [probe release];
    [a release];
    [pool drain];
    CHECK(delegateDealloced, "CAAnimation dealloc should release its delegate");
}

static void testRendererLifecycleSpeedAndMask(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = [CALayer layer];
    CALayer *mask = [CALayer layer];
    [root setMask: mask];
    CARenderer *renderer = [CARenderer rendererWithCGLContext: NULL options: nil];
    [renderer setLayer: root];

    CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath: @"opacity"];
    anim.duration = 1.0;
    anim.speed = 2.0f; // effective duration = 0.5s
    AnimDelegateProbe *probe = [[[AnimDelegateProbe alloc] init] autorelease];
    anim.delegate = probe;

    CABasicAnimation *maskAnim = [CABasicAnimation animationWithKeyPath: @"opacity"];
    maskAnim.duration = 0.2;
    maskAnim.autoreverses = YES; // effective duration = 0.4s
    AnimDelegateProbe *maskProbe = [[[AnimDelegateProbe alloc] init] autorelease];
    maskAnim.delegate = maskProbe;

    [root addAnimation: anim forKey: @"fade"];
    [mask addAnimation: maskAnim forKey: @"maskFade"];
    CHECK([root animationForKey: @"fade"] == anim, "animation attached");

    [renderer beginFrameAtTime: 100.0 timeStamp: NULL];
    [renderer endFrame];
    CHECK(probe->_starts == 1, "animationDidStart: called once at t=100.0 (got %d)", probe->_starts);
    CHECK(probe->_stops == 0, "not stopped at start");
    CHECK(maskProbe->_starts == 1 && maskProbe->_stops == 0, "mask animation started");

    // At t=100.3, maskAnim (autoreverses, 0.4s) is still running.
    [renderer beginFrameAtTime: 100.3 timeStamp: NULL];
    [renderer endFrame];
    CHECK(maskProbe->_stops == 0, "autoreverses mask animation still running at t=100.3");

    // At t=100.45, maskAnim (>0.4s) finished, root anim (<0.5s) still running.
    [renderer beginFrameAtTime: 100.45 timeStamp: NULL];
    [renderer endFrame];
    CHECK(maskProbe->_stops == 1 && maskProbe->_lastFinished == YES, "mask animation finished at t=100.45");
    CHECK(probe->_stops == 0, "still running at t=100.45 with speed=2.0");

    // At t=100.6 (> 100.0 + 0.5), root anim finished and removed.
    [renderer beginFrameAtTime: 100.6 timeStamp: NULL];
    [renderer endFrame];
    CHECK(probe->_stops == 1, "animationDidStop: called once at t=100.6 (got %d)", probe->_stops);
    CHECK(probe->_lastFinished == YES, "finished should be YES");
    CHECK([root animationForKey: @"fade"] == nil, "removedOnCompletion=YES should remove key");
    [pool drain];
}

static void testRetainedAndSharedIsolation(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = [CALayer layer];
    CALayer *sibling = [CALayer layer];
    [root addSublayer: sibling];
    CARenderer *renderer = [CARenderer rendererWithCGLContext: NULL options: nil];
    [renderer setLayer: root];

    CABasicAnimation *shared = [CABasicAnimation animationWithKeyPath: @"opacity"];
    shared.duration = 0.2;
    shared.removedOnCompletion = NO;
    AnimDelegateProbe *probe = [[[AnimDelegateProbe alloc] init] autorelease];
    shared.delegate = probe;

    [root addAnimation: shared forKey: @"keep"];
    [sibling addAnimation: shared forKey: @"keep2"];

    [renderer beginFrameAtTime: 200.0 timeStamp: NULL];
    [renderer endFrame];
    CHECK(probe->_starts == 2, "shared animation on two layers should fire didStart twice (got %d)", probe->_starts);

    [sibling removeAnimationForKey: @"keep2"];
    CHECK(probe->_stops == 1 && probe->_lastFinished == NO, "early removal of sibling fires finished=NO");

    [renderer beginFrameAtTime: 200.3 timeStamp: NULL];
    [renderer endFrame];
    [renderer beginFrameAtTime: 200.5 timeStamp: NULL];
    [renderer endFrame];

    CHECK(probe->_stops == 2, "root entry still completes with didStop once (got %d)", probe->_stops);
    CHECK(probe->_lastFinished == YES, "finished=YES when retained");
    CHECK([root animationForKey: @"keep"] == shared, "animation kept when removedOnCompletion=NO");
    [pool drain];
}

static void testEarlyRemovalAndReplacement(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = [CALayer layer];
    CARenderer *renderer = [CARenderer rendererWithCGLContext: NULL options: nil];
    [renderer setLayer: root];

    CABasicAnimation *a1 = [CABasicAnimation animationWithKeyPath: @"opacity"];
    a1.duration = 10.0;
    AnimDelegateProbe *p1 = [[[AnimDelegateProbe alloc] init] autorelease];
    a1.delegate = p1;

    CABasicAnimation *a2 = [CABasicAnimation animationWithKeyPath: @"opacity"];
    a2.duration = 10.0;
    AnimDelegateProbe *p2 = [[[AnimDelegateProbe alloc] init] autorelease];
    a2.delegate = p2;

    [root addAnimation: a1 forKey: @"k"];
    [renderer beginFrameAtTime: 300.0 timeStamp: NULL];
    [renderer endFrame];

    // Re-add same animation under same key -> previous stops with finished=NO.
    [root addAnimation: a1 forKey: @"k"];
    CHECK(p1->_stops == 1 && p1->_lastFinished == NO, "re-adding same animation stops previous with finished=NO");

    // Replace key "k" -> a1 stops with finished=NO.
    [root addAnimation: a2 forKey: @"k"];
    CHECK(p1->_stops == 2 && p1->_lastFinished == NO, "replaced animation stops with finished=NO");

    // removeAnimationForKey: -> a2 stops with finished=NO.
    [root removeAnimationForKey: @"k"];
    CHECK(p2->_stops == 1 && p2->_lastFinished == NO, "removed animation stops with finished=NO");

    // removeAllAnimations -> stops with finished=NO.
    CABasicAnimation *a3 = [CABasicAnimation animationWithKeyPath: @"position"];
    a3.duration = 10.0;
    AnimDelegateProbe *p3 = [[[AnimDelegateProbe alloc] init] autorelease];
    a3.delegate = p3;
    [root addAnimation: a3 forKey: @"m"];
    [root removeAllAnimations];
    CHECK(p3->_stops == 1 && p3->_lastFinished == NO, "removeAllAnimations stops with finished=NO");
    [pool drain];
}

static void testTransactionCompletionUnhosted(void) {
#if __BLOCKS__
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *layer = [CALayer layer];
    __block BOOL completed = NO;
    [CATransaction begin];
    [CATransaction setCompletionBlock: ^{ completed = YES; }];
    CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath: @"opacity"];
    anim.duration = 0.05;
    [layer addAnimation: anim forKey: @"fade"];
    [CATransaction commit];
    spinRunLoop(0.1);
    CHECK(completed, "unhosted layer animation must not hang CATransaction completionBlock");
    [pool drain];
#endif
}

static void testTransactionCompletionHosted(void) {
#if __BLOCKS__
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 64, 64)
                                                styleMask: NSBorderlessWindowMask
                                                  backing: NSBackingStoreBuffered
                                                    defer: NO];
    [win setReleasedWhenClosed: NO];
    NSView *view = [win contentView];
    [view setWantsLayer: YES];
    [win orderFront: nil];
    CALayer *layer = [view layer];
    if (layer != nil) {
        __block BOOL completed = NO;
        __block BOOL stoppedBeforeCompletion = NO;

        AnimDelegateProbe *probe = [[[AnimDelegateProbe alloc] init] autorelease];
        [CATransaction begin];
        [CATransaction setCompletionBlock: ^{
            completed = YES;
            stoppedBeforeCompletion = (probe->_stops == 1);
        }];
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath: @"opacity"];
        anim.duration = 0.15;
        anim.delegate = probe;
        [layer addAnimation: anim forKey: @"fade"];
        [CATransaction commit];

        spinRunLoop(0.05);
        CHECK(!completed, "CATransaction completionBlock should wait while hosted animation is running");

        spinRunLoop(0.30);
        BOOL animStopped = (probe->_stops == 1);
        CHECK(animStopped, "hosted animation must complete");
        CHECK(completed, "CATransaction completionBlock should run after hosted animation stops");
        CHECK(stoppedBeforeCompletion, "animationDidStop should fire before completionBlock");
    }
    [win close];
    [win release];
    [pool drain];
#endif
}

int main(void) {
    testDefaultsAndDealloc();
    testRendererLifecycleSpeedAndMask();
    testRetainedAndSharedIsolation();
    testEarlyRemovalAndReplacement();
    testTransactionCompletionUnhosted();
    testTransactionCompletionHosted();
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
