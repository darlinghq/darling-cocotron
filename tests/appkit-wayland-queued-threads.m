/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// Any thread that orders or minimizes a window queues work on the Wayland connection, which the main thread runs. Here a
// second thread queues a lot of it while the main thread runs what is there and queues more: every call has to run once,
// on the main thread, those of one thread in their order, and the last ones without anything else happening.
// Needs a compositor: run with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY set to the compositor's socket (a host
// path). Prints SKIP when the backend is not selected.
#import <AppKit/AppKit.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

enum { CALLS = 50000 };

@interface NSObject (WaylandQueuedThreadsProbe)
+ (id) currentDisplay;
- (void) performAfterRunLoopPassTarget: (id) target action: (SEL) action object: (id) object other: (id) other;
- (void) performAfterDispatchTarget: (id) target action: (SEL) action object: (id) object other: (id) other;
@end

extern id _CGSConnectionForID(uint32_t connection);
extern uint32_t CGSMainConnectionID(void);

@interface Counter : NSObject {
@public
    int ran, outOfOrder, offMain;
}
- (void) run: (NSNumber *) number;
@end

@implementation Counter
- (void) run: (NSNumber *) number {
    if ([number intValue] != ran)
        outOfOrder++;
    if (!pthread_main_np())
        offMain++;
    ran++;
}
@end

static id queue; // the display of AppKit or the connection of CoreGraphics
static BOOL isDisplay;
static Counter *counters[2]; // the main thread's calls and the other's

static void add(int thread, int number) {
    NSNumber *object = [[NSNumber alloc] initWithInt: number];
    if (isDisplay)
        [queue performAfterRunLoopPassTarget: counters[thread] action: @selector(run:) object: object other: nil];
    else
        [queue performAfterDispatchTarget: counters[thread] action: @selector(run:) object: object other: nil];
    [object release];
}

static void *addFromThread(void *ignored) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    for (int i = 0; i < CALLS; i++)
        add(1, i);
    [pool drain];
    return NULL;
}

static int runBoth(id target, BOOL display, const char *name) {
    int failed = 0;

    queue = target;
    isDisplay = display;
    for (int i = 0; i < 2; i++)
        counters[i] = [Counter new];

    pthread_t thread;
    pthread_create(&thread, NULL, addFromThread, NULL);
    int added = 0;
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 60];
    while ((counters[0]->ran < CALLS || counters[1]->ran < CALLS) && [end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        for (int i = 0; i < 100 && added < CALLS; i++)
            add(0, added++);
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                                 beforeDate: [NSDate dateWithTimeIntervalSinceNow: added < CALLS ? 0 : 1]];
        [pool drain];
    }
    pthread_join(thread, NULL);

    for (int i = 0; i < 2; i++) {
        BOOL ok = counters[i]->ran == CALLS && counters[i]->outOfOrder == 0 && counters[i]->offMain == 0;
        printf("%s: %s, queued by the %s thread: %d of %d ran, %d out of order, %d off the main thread\n",
               ok ? "ok" : "FAIL", name, i ? "second" : "main", counters[i]->ran, CALLS, counters[i]->outOfOrder,
               counters[i]->offMain);
        fflush(stdout);
        failed += !ok;
    }
    return failed;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        const char *backend = getenv("DARLING_APPKIT_BACKEND");
        if (backend == NULL || strcasecmp(backend, "wayland") != 0 || getenv("WAYLAND_DISPLAY") == NULL) {
            printf("SKIP: needs DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY\n");
            return 0;
        }
        [NSApplication sharedApplication];

        int failed = 0;
        // With an argument, only one of the two: "display" or "connection".
        if (argc < 2 || strcmp(argv[1], "display") == 0)
            failed += runBoth([NSClassFromString(@"NSDisplay") currentDisplay], YES, "the display of AppKit");
        if (argc < 2 || strcmp(argv[1], "connection") == 0)
            failed += runBoth(_CGSConnectionForID(CGSMainConnectionID()), NO, "the connection of CoreGraphics");
        printf(failed ? "FAILED %d\n" : "ALL PASSED\n", failed);
        return failed != 0;
    }
}
