#import <Foundation/Foundation.h>
#import <QuartzCore/CADisplayLink.h>
#include <mach/mach_time.h>
#include <math.h>
#include <stdint.h>
#include <stdlib.h>

// QUIRK test (test_quirk_will_fire_handler): +[CADisplayLink setWillFireHandler:] is private. On macOS 26.7.3 the
// block runs on the main thread before the targets of the main thread's display links, once per frame however many
// links fire, not for links on other threads, with a pointer to a frame record (host time, period, ..., a count).
@interface CADisplayLink (WillFireHandlerPrivate)
+ (void)setWillFireHandler:(id)handler;
@end

typedef struct {
    uint64_t hostTime;
    uint64_t period;
    uint64_t unknown[2];
    uint64_t count;
} Frame;

static int failures;
static BOOL tokenDeallocated;
static int calls, badArgument, notMain;
static uint64_t lastCount, lastHostTime, lastPeriod;
static BOOL countSteps = YES, timeRises = YES;
static NSMutableArray *order;

static void expect(BOOL condition, NSString *message)
{
    if (!condition)
    {
        NSLog(@"FAIL: %@", message);
        failures++;
    }
}

@interface Token : NSObject
@end
@implementation Token
- (void)dealloc
{
    tokenDeallocated = YES;
    [super dealloc];
}
@end

@interface Target : NSObject
{
@public
    int frames;
}
- (void)frame:(CADisplayLink *)link;
@end
@implementation Target
- (void)frame:(CADisplayLink *)link
{
    frames++;
    if ([order count] < 20)
        [order addObject:@"target"];
}
@end

static void runFor(NSTimeInterval seconds)
{
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
    @autoreleasepool
    {
        expect([CADisplayLink respondsToSelector:@selector(setWillFireHandler:)],
               @"CADisplayLink answers +setWillFireHandler:");
        order = [[NSMutableArray alloc] init];

        Token *token = [[Token alloc] init];
        void (^handler)(const Frame *) = ^(const Frame *frame) {
            (void)token;
            calls++;
            if (![NSThread isMainThread])
                notMain++;
            if (frame == NULL || frame->period == 0 || frame->hostTime == 0)
            {
                badArgument++;
                return;
            }
            if (lastCount != 0 && frame->count != lastCount + 1)
                countSteps = NO;
            if (lastHostTime != 0 && frame->hostTime <= lastHostTime)
                timeRises = NO;
            lastCount = frame->count;
            lastHostTime = frame->hostTime;
            lastPeriod = frame->period;
            if ([order count] < 20)
                [order addObject:@"handler"];
        };
        [CADisplayLink setWillFireHandler:handler];
        [token release];
        expect(!tokenDeallocated, @"the handler is copied and kept");

        // One link on the main run loop: the handler runs before each firing of the target.
        Target *target = [[Target alloc] init];
        CADisplayLink *link = [CADisplayLink displayLinkWithTarget:target selector:@selector(frame:)];
        [link addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
        runFor(0.3);
        [link invalidate];
        expect(target->frames > 0, @"the display link still fires its target");
        expect(calls == target->frames, [NSString stringWithFormat:@"the handler runs once a frame (%d calls, %d frames)", calls, target->frames]);
        expect(notMain == 0, @"the handler runs on the main thread");
        expect(badArgument == 0, @"the handler gets a frame record with a host time and a period");
        expect(countSteps, @"the frame record's count goes up by one each call");
        expect(timeRises, @"the frame record's host time goes up");
        mach_timebase_info_data_t timebase;
        mach_timebase_info(&timebase);
        double periodSeconds = (double) lastPeriod * timebase.numer / timebase.denom / 1e9;
        expect(fabs(periodSeconds - [link duration]) < 0.0005,
               [NSString stringWithFormat:@"the period is the link's duration (%f, %f)", periodSeconds, [link duration]]);
        BOOL alternates = [order count] >= 4;
        for (NSUInteger i = 0; i < [order count]; i++)
            if (![[order objectAtIndex:i] isEqual:(i % 2 == 0 ? @"handler" : @"target")])
                alternates = NO;
        expect(alternates, [NSString stringWithFormat:@"the handler runs before the target: %@", [order componentsJoinedByString:@","]]);

        // Two links: one call a frame, not one per link.
        Target *other = [[Target alloc] init];
        int callsBefore = calls;
        target->frames = 0;
        CADisplayLink *first = [CADisplayLink displayLinkWithTarget:target selector:@selector(frame:)];
        CADisplayLink *second = [CADisplayLink displayLinkWithTarget:other selector:@selector(frame:)];
        [first addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
        [second addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
        runFor(0.5);
        [first invalidate];
        [second invalidate];
        int twoLinkCalls = calls - callsBefore;
        int firings = target->frames + other->frames;
        expect(twoLinkCalls > 0 && twoLinkCalls * 4 < firings * 3,
               [NSString stringWithFormat:@"two links: one call a frame (%d calls, %d firings)", twoLinkCalls, firings]);

        // A link on another thread's run loop: no call.
        callsBefore = calls;
        __block int threadFrames = 0;
        Target *threadTarget = [[Target alloc] init];
        NSThread *thread = [[NSThread alloc] initWithBlock:^{
            CADisplayLink *l = [CADisplayLink displayLinkWithTarget:threadTarget selector:@selector(frame:)];
            [l addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
            [l invalidate];
            threadFrames = threadTarget->frames;
        }];
        [thread start];
        runFor(0.5);
        expect(threadFrames > 0, @"the link on another thread fires its target");
        expect(calls == callsBefore, @"the handler does not run for a link on another thread");

        // Cleared: no more calls, and the block is released.
        [CADisplayLink setWillFireHandler:nil];
        expect(tokenDeallocated, @"clearing the handler releases the block");
        callsBefore = calls;
        CADisplayLink *after = [CADisplayLink displayLinkWithTarget:target selector:@selector(frame:)];
        [after addToRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
        runFor(0.2);
        [after invalidate];
        expect(calls == callsBefore, @"a cleared handler is not called");

        [thread release];
        [threadTarget release];
        [other release];
        [target release];
        [order release];
        NSLog(failures == 0 ? @"PASS: CADisplayLink +setWillFireHandler:" : @"FAILED");
    }
    return failures == 0 ? 0 : 1;
}
