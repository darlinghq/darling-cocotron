/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// One drain of the X11 connection ends even when handling an event makes the next one arrive: it must not keep the
// run loop's timers waiting, and the events left over are still handled by the run loop.
// Needs an X server: run with DARLING_APPKIT_BACKEND=x11 (or unset) and DISPLAY. Prints SKIP without the X11 backend.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>

@interface NSObject (X11DrainProbe)
+ (id) currentDisplay;
- (void) processPendingEvents;
@end

static NSWindow *window;
static int handled, limit = 100000, ticks;
static void (*original)(id, SEL, void *, id);

// Every handled event causes another one (a property change of the own window), which is there before the next look.
static void hook(id self, SEL _cmd, void *event, id observer) {
    original(self, _cmd, event, observer);
    if (++handled < limit) {
        [window setTitle: [NSString stringWithFormat: @"%d", handled]];
        usleep(2000);
    }
}

@interface Ticker : NSObject
@end
@implementation Ticker
- (void) tick: (NSTimer *) timer { ticks++; }
@end

static void on_alarm(int sig) {
    static const char message[] = "FAIL: one drain did not end\n";
    write(1, message, sizeof(message) - 1);
    _exit(1);
}

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    Class connection = NSClassFromString(@"CGSConnectionX11");
    Method method = class_getInstanceMethod(connection, NSSelectorFromString(@"_dispatchEvent:observer:"));
    id display = [NSClassFromString(@"NSDisplay") currentDisplay];
    if (method == NULL || ![NSStringFromClass([display class]) isEqualToString: @"X11Display"]) {
        printf("SKIP: needs the X11 backend\n");
        return 77;
    }
    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(10, 10, 200, 100)
                                         styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    [window makeKeyAndOrderFront: nil];
    spin(1.0);

    original = (void (*)(id, SEL, void *, id)) method_setImplementation(method, (IMP) hook);
    signal(SIGALRM, on_alarm);
    alarm(30);
    [window setTitle: @"start"];
    [display processPendingEvents]; // sends the request
    usleep(100000);                 // the event it causes arrives
    int before = handled;
    [display processPendingEvents];
    int first = handled - before;

    [NSTimer scheduledTimerWithTimeInterval: 0.05 target: [Ticker new] selector: @selector(tick:) userInfo: nil repeats: YES];
    for (int i = 0; i < 20; i++)
        spin(0.05);
    alarm(0);
    int during = handled - before - first, fired = ticks;
    limit = 0;

    printf("first drain %d events, then %d, timer fired %d times\n", first, during, fired);
    int failed = 0;
    if (first < 1) { printf("FAIL: the drain handled nothing\n"); failed = 1; }
    if (during < 10) { printf("FAIL: the run loop did not go on with the events\n"); failed = 1; }
    if (fired < 5) { printf("FAIL: the timer was kept waiting\n"); failed = 1; }
    if (!failed)
        printf("ALL-PASS\n");
    [pool drain];
    return failed;
}
