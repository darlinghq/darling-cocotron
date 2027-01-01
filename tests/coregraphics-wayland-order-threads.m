// CFLAGS: -framework CoreGraphics -framework CoreFoundation
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Threads show and hide windows of their own while the main thread runs its run loop and shows and hides one as well.
// Every window call succeeds and the program lives on. (On Wayland a window is shown after an answer of the compositor,
// which every one of these threads waits for.)
// Prints PASS/FAIL lines. The time in seconds can be given as the argument (default 6).
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CoreGraphicsPrivate.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

enum { kThreads = 2 };

struct work {
    pthread_t thread;
    CGSConnectionID connection;
    CGSWindowID window;
    int rounds, failed;
};

static volatile int stop;
static int failures;

static void expect(int ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void showAndHide(struct work *work) {
    if (CGSOrderWindow(work->connection, work->window, kCGSOrderAbove, 0) != kCGErrorSuccess ||
        CGSOrderWindow(work->connection, work->window, kCGSOrderOut, 0) != kCGErrorSuccess)
        work->failed++;
    work->rounds++;
}

static void *run(void *argument) {
    while (!stop)
        showAndHide(argument);
    return NULL;
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    double seconds = argc > 1 ? atof(argv[1]) : 6;
    CGSConnectionID connection = CGSMainConnectionID();
    struct work work[kThreads + 1] = {{0}};
    for (int i = 0; i <= kThreads; i++) {
        CGRect frame = CGRectMake(100 + 250 * i, 100, 200, 150);
        CGSRegionRef region = NULL;
        work[i].connection = connection;
        if (CGSNewRegionWithRect(&frame, &region) != kCGErrorSuccess ||
            CGSNewWindow(connection, 0, 0, 0, region, &work[i].window) != kCGErrorSuccess) {
            printf("FAIL: no window\n");
            return 1;
        }
        CGSReleaseRegion(region);
    }
    for (int i = 0; i < kThreads; i++)
        pthread_create(&work[i].thread, NULL, run, &work[i]);

    CFAbsoluteTime end = CFAbsoluteTimeGetCurrent() + seconds;
    while (CFAbsoluteTimeGetCurrent() < end) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.02, false);
        showAndHide(&work[kThreads]);
    }
    // The threads need nothing of the main thread, which waits for them here.
    stop = 1;
    for (int i = 0; i < kThreads; i++)
        pthread_join(work[i].thread, NULL);

    int least = work[0].rounds, failed = 0;
    for (int i = 0; i <= kThreads; i++) {
        printf("window %d: shown %d times, %d failed\n", i, work[i].rounds, work[i].failed);
        failed += work[i].failed;
        if (work[i].rounds < least)
            least = work[i].rounds;
    }
    expect(failed == 0, "every window call succeeds");
    expect(least > 10, "every thread goes on showing its window");
    expect(CGSOrderWindow(connection, work[0].window, kCGSOrderAbove, 0) == kCGErrorSuccess, "the main thread shows a thread's window");
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.2, false);
    for (int i = 0; i <= kThreads; i++)
        CGSReleaseWindow(connection, work[i].window);
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures != 0;
}
