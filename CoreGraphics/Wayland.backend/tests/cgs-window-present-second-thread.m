/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window goes on showing new frames after another thread has presented some (-[CGSWindow presentBackingBytes:...]) while the
// main thread handled the compositor's events. The main thread can read the release of a buffer while the other thread is
// still in the present that committed it: the compositor may release the buffer at once, or the main thread has meanwhile
// presented the window's other buffer. The window's commit observer, which AppKit uses for a window's subsurfaces, runs in
// the present after the commit; the observer of this test waits there on the other thread, for the main thread to get that
// far. The main thread presents one more frame at the end, which has to be committed.
// Then one thread presents a frame while the other one is still in the present of the frame before. The later frame has to be
// committed as well, although nothing is drawn after it.
// Run it with DARLING_APPKIT_BACKEND=wayland in a compositor of its own; SKIP on another backend. Prints FAIL lines, then
// "RESULT failures=n". Build with -framework Foundation -framework CoreGraphics.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CGSWindow.h>
#import <CoreGraphics/CoreGraphics.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <unistd.h>

enum { W = 200, H = 100, FRAMES = 4 };
static uint32_t pixels[W * H];
static CGSWindow *window;
static int applied;
static atomic_int commits, finished, inside;
static BOOL frameInside;

@interface CGSWindow (CommitObserver)
- (void) setSurfaceCommitObserver: (id) observer;
@end

@interface Observer : NSObject
@end
@implementation Observer
- (id) willCommitParentSurface {
    return nil;
}
- (void) didCommitParentSurface: (id) token {
    atomic_fetch_add(&commits, 1);
    if (frameInside) {
        // Until the other thread's frame has been presented.
        frameInside = NO;
        atomic_store(&finished, 0);
        atomic_store(&inside, 1);
        while (!atomic_load(&finished))
            usleep(1000);
    } else if (!pthread_main_np()) {
        usleep(100000);
    }
}
@end

static void onEvent(CGSWindow *sender, const CGSToplevelEvent *event, void *info) {
    if (event->kind == kCGSToplevelEventConfigured) {
        applied++;
        [sender toplevelConfigureApplied];
    }
}

// Asking for the state of a key sends what is queued and takes the compositor's events.
static void spin(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, 0);
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.002]];
    }
}

static void present(id owner, uint32_t colour) {
    for (int i = 0; i < W * H; i++)
        pixels[i] = colour;
    [window presentBackingBytes: pixels width: W height: H bytesPerRow: W * 4 damage: CGRectMake(0, 0, W, H) opaque: YES owner: owner];
}

static void *presentOne(void *owner) {
    @autoreleasepool {
        present(owner, 0xFF00FF00);
    }
    atomic_store(&finished, 1);
    return NULL;
}

static void *presentWhileInside(void *owner) {
    while (!atomic_load(&inside))
        usleep(1000);
    return presentOne(owner);
}

static int checkFrameInside(id owner, BOOL mainFirst) {
    pthread_t thread;
    int before = atomic_load(&commits);
    atomic_store(&inside, 0);
    frameInside = YES;
    if (mainFirst) {
        pthread_create(&thread, NULL, presentWhileInside, owner);
        present(owner, 0xFFFF0000);
    } else {
        pthread_create(&thread, NULL, presentOne, owner);
        presentWhileInside(owner);
    }
    pthread_join(thread, NULL);
    spin(1.0);
    int seen = atomic_load(&commits) - before;
    printf("%d commits for two frames, the first one of the %s thread\n", seen, mainFirst ? "main" : "other");
    if (seen < 2) {
        printf("FAIL: a frame presented while the other thread was in a present was not committed\n");
        return 1;
    }
    return 0;
}

int main(void) {
    @autoreleasepool {
        CGSToplevelAttributes attributes = {.frame = CGRectMake(100, 100, W, H), .unmanaged = NO, .translucent = NO};
        window = _CGSNewToplevelWindow(&attributes);
        if (![window respondsToSelector: @selector(setSurfaceCommitObserver:)]) {
            printf("SKIP: the Wayland backend is not in use\n");
            return 0;
        }
        int failures = 0;
        id owner = [[NSObject new] autorelease];
        [window setToplevelEventProc: onEvent info: NULL];
        [window setPresentedBackingScale: 120 integerScale: 1 logicalSize: CGSizeMake(W, H)];
        [window setSurfaceCommitObserver: [Observer new]];
        [window orderWindow: kCGSOrderIn relativeTo: nil];
        for (int i = 0; i < 100 && applied == 0; i++)
            spin(0.05);
        present(owner, 0xFFFF0000);
        spin(0.5);
        if (atomic_load(&commits) == 0) {
            printf("FAIL: the first frame was not committed\n");
            failures++;
        }

        for (int i = 0; i < FRAMES; i++) {
            pthread_t thread;
            atomic_store(&finished, 0);
            pthread_create(&thread, NULL, presentOne, owner);
            while (!atomic_load(&finished))
                spin(0.002);
            pthread_join(thread, NULL);
            spin(0.2);
        }
        int before = atomic_load(&commits);
        present(owner, 0xFF0000FF);
        spin(1.0);
        printf("%d commits, then %d for the last frame\n", before, atomic_load(&commits) - before);
        if (atomic_load(&commits) == before) {
            printf("FAIL: a frame presented after those of another thread was not committed\n");
            failures++;
        }
        failures += checkFrameInside(owner, YES);
        failures += checkFrameInside(owner, NO);
        printf("RESULT failures=%d\n", failures);
        return failures != 0;
    }
}
