// Copyright (C) 2026 Darling contributors
//
// A second thread may draw into a window between -lockFocusIfCanDraw and -unlockFocus (Threading Programming Guide), which
// begins with the window's context for that thread. Here it asks for that context while the main thread resizes the window,
// which gives up the contexts of the old size. The context has to stay valid while the thread has it, and after the resize
// the thread has to get one of the new size.
#import <AppKit/AppKit.h>
#include <pthread.h>
#include <stdio.h>

enum { ROUNDS = 20000 };

static NSWindow *window;
static int arrived, asking;
static int wrongSize, noContext;

// Both threads leave this together.
static void meet(int number) {
    __atomic_add_fetch(&arrived, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&arrived, __ATOMIC_ACQUIRE) < 2 * number)
        ;
}

static size_t widthOfContext(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    CGContextRef context = (CGContextRef) [[window graphicsContext] graphicsPort];
    size_t width = context != NULL ? CGBitmapContextGetWidth(context) : 0;
    [pool drain];
    return width;
}

static size_t expectedWidth(int round) {
    return (100 + round % 50) * [window backingScaleFactor];
}

static void *ask(void *ignored) {
    for (int round = 0; round < ROUNDS; round++) {
        meet(2 * round + 1);
        // During the resize the old and the new size are both right.
        while (__atomic_load_n(&asking, __ATOMIC_ACQUIRE) == round)
            noContext += widthOfContext() == 0;
        meet(2 * round + 2);
        wrongSize += widthOfContext() != expectedWidth(round);
    }
    return NULL;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 90, 80)
                                             styleMask: NSWindowStyleMaskBorderless
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        widthOfContext();

        pthread_t thread;
        pthread_create(&thread, NULL, ask, NULL);
        for (int round = 0; round < ROUNDS; round++) {
            @autoreleasepool {
                meet(2 * round + 1);
                [window setFrame: NSMakeRect(100, 100, 100 + round % 50, 80) display: NO];
                widthOfContext();
                __atomic_store_n(&asking, round + 1, __ATOMIC_RELEASE);
                meet(2 * round + 2);
            }
        }
        pthread_join(thread, NULL);

        printf("%s: the thread had no context %d times\n", noContext ? "FAIL" : "ok", noContext);
        printf("%s: %d of %d contexts did not have the size of the window after the resize\n", wrongSize ? "FAIL" : "ok",
               wrongSize, ROUNDS);
        printf(noContext || wrongSize ? "FAILED\n" : "ALL PASSED\n");
        return noContext || wrongSize;
    }
}
