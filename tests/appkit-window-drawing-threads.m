// Copyright (C) 2026 Darling contributors
//
// First the main thread and another one take turns while both have the focus, so that nothing depends on the scheduling: each
// has to keep its own clip and colour.
//
// Then two threads draw into one window, each into its half, between -lockFocusIfCanDraw and -unlockFocus with -flushGraphics
// after it, as the Threading Programming Guide allows, while the main thread resizes the window and draws its background.
// Each thread has its own clip, transform and colour, and the pixels of both have to be right after every round. In the last
// round the main thread shows the window when the threads have locked the focus but not drawn yet. Then it only runs its
// run loop, and what the threads flush has to get to the screen, which appkit-window-drawing-threads.sh looks at. The view
// has no layer, so all three draw into the window itself.
//   appkit-window-drawing-threads [seconds to stay after READY]
#import <AppKit/AppKit.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { ROUNDS = 150, RESIZES = 6, HEIGHT = 200 };

static NSWindow *window;
static NSView *view;
static int turn, arrived, resizing, drawn;

static void waitForTurn(int number) {
    while (__atomic_load_n(&turn, __ATOMIC_ACQUIRE) < number)
        usleep(50);
}

static void endTurn(void) {
    __atomic_add_fetch(&turn, 1, __ATOMIC_ACQ_REL);
}

static void fill(NSRect rect, CGFloat red, CGFloat green, CGFloat blue) {
    [[NSColor colorWithDeviceRed: red green: green blue: blue alpha: 1] set];
    NSRectFill(rect);
}

static void *otherInTurn(void *unused) {
    @autoreleasepool {
        waitForTurn(1);
        BOOL focused = [view lockFocusIfCanDraw];
        if (focused)
            [NSBezierPath clipRect: NSMakeRect(40, 0, 20, 20)];
        endTurn();
        waitForTurn(3);
        if (focused) {
            fill([view bounds], 0, 1, 0);
            [view unlockFocus];
        }
        endTurn();
    }
    return NULL;
}

// All three threads leave this together.
static void meet(int number) {
    __atomic_add_fetch(&arrived, 1, __ATOMIC_ACQ_REL);
    while (__atomic_load_n(&arrived, __ATOMIC_ACQUIRE) < 3 * number)
        usleep(50);
}

// White, then a colour over it that lets half of it through in small pieces, or in the last round just the colour.
static void drawHalf(BOOL right, BOOL plain) {
    NSRect half = [view bounds];
    half.size.width /= 2;
    if (right)
        half.origin.x += half.size.width;
    [NSBezierPath clipRect: half];
    if (!plain) {
        [[NSColor colorWithDeviceRed: 1 green: 1 blue: 1 alpha: 1] set];
        NSRectFill(half);
    }
    [[NSColor colorWithDeviceRed: right ? 0 : 1 green: 0 blue: right ? 1 : 0 alpha: plain ? 1 : 0.5] set];
    for (int y = 0; y < HEIGHT; y += 10) {
        [NSGraphicsContext saveGraphicsState];
        [NSBezierPath clipRect: NSMakeRect(half.origin.x, y, half.size.width, 10)];
        NSRectFillUsingOperation([view bounds], NSCompositingOperationSourceOver);
        [NSGraphicsContext restoreGraphicsState];
    }
}

static void drawInWindow(BOOL right, BOOL last) {
    @autoreleasepool {
        if (![view lockFocusIfCanDraw])
            return;
        if (last) {
            meet(2 * ROUNDS + 1);
            meet(2 * ROUNDS + 2); // the main thread has shown the window
        }
        drawHalf(right, last);
        [view unlockFocus];
        [[window graphicsContext] flushGraphics];
    }
}

static void *drawer(void *argument) {
    BOOL right = argument != NULL;
    for (int round = 0; round < ROUNDS; round++) {
        meet(2 * round + 1);
        while (__atomic_load_n(&resizing, __ATOMIC_ACQUIRE) == round)
            drawInWindow(right, NO);
        meet(2 * round + 2);
        drawInWindow(right, round == ROUNDS - 1);
        __atomic_add_fetch(&drawn, 1, __ATOMIC_ACQ_REL);
    }
    return NULL;
}

static NSBitmapImageRep *picture(void) {
    [view lockFocus];
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect: [view bounds]] autorelease];
    [view unlockFocus];
    return rep;
}

// How many points do not have the colour that the thread with the clip around them gave them last.
static int wrongAfterTurns(void) {
    pthread_t thread;
    pthread_create(&thread, NULL, otherInTurn, NULL);
    [view lockFocus];
    fill([view bounds], 1, 1, 1);
    [NSBezierPath clipRect: NSMakeRect(0, 0, 20, 20)];
    endTurn();
    waitForTurn(2);
    fill([view bounds], 1, 0, 0);
    endTurn();
    waitForTurn(4);
    fill(NSMakeRect(0, 0, 10, HEIGHT), 0, 0, 1);
    [view unlockFocus];
    pthread_join(thread, NULL);

    struct { int x, y; NSUInteger color[3]; const char *what; } points[] = {
        {15, 10, {255, 0, 0}, "the main thread's clip, drawn while the other thread has the focus"},
        {5, 10, {0, 0, 255}, "the main thread's clip, drawn after the other thread"},
        {50, 10, {0, 255, 0}, "the other thread's clip"},
        {5, 60, {255, 255, 255}, "above the main thread's clip"},
        {80, 80, {255, 255, 255}, "outside of both clips"},
    };
    NSBitmapImageRep *rep = picture();
    int scale = [rep pixelsHigh] / HEIGHT, red = ([rep bitmapFormat] & NSBitmapFormatAlphaFirst) != 0, wrong = 0;
    for (size_t i = 0; i < sizeof(points) / sizeof(points[0]); i++) {
        NSUInteger pixel[4] = {0};
        [rep getPixel: pixel atX: points[i].x * scale y: (HEIGHT - points[i].y) * scale];
        BOOL right = memcmp(pixel + red, points[i].color, sizeof(points[i].color)) == 0;
        printf("%s: %s is %d %d %d\n", right ? "ok" : "FAIL", points[i].what, (int) pixel[red], (int) pixel[red + 1],
               (int) pixel[red + 2]);
        wrong += !right;
    }
    fflush(stdout);
    return wrong;
}

// The pixels of a half that are not as the one in its middle, and that one's value.
static int uneven(NSBitmapImageRep *rep, BOOL right, NSUInteger value[4]) {
    int wide = [rep pixelsWide], high = [rep pixelsHigh], wrong = 0;
    [rep getPixel: value atX: right ? wide * 3 / 4 : wide / 4 y: high / 2];
    for (int y = 0; y < high; y++)
        for (int x = right ? wide / 2 : 0; x < (right ? wide : wide / 2); x++) {
            NSUInteger pixel[4] = {0};
            [rep getPixel: pixel atX: x y: y];
            wrong += memcmp(pixel, value, sizeof(pixel)) != 0;
        }
    return wrong;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, HEIGHT)
                                             styleMask: NSWindowStyleMaskBorderless
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        [window setHasShadow: NO];
        view = [window contentView];
        [window orderFrontRegardless];
        [window display];

        int wrongPoints = wrongAfterTurns();

        // What a half looks like when one thread draws.
        NSUInteger expected[2][4] = {{0}}, found[4] = {0};
        for (int right = 0; right < 2; right++) {
            [view lockFocus];
            [NSGraphicsContext saveGraphicsState];
            drawHalf(right, NO);
            [NSGraphicsContext restoreGraphicsState];
            [view unlockFocus];
            uneven(picture(), right, expected[right]);
        }

        pthread_t threads[2];
        for (long i = 0; i < 2; i++)
            pthread_create(&threads[i], NULL, drawer, (void *) i);
        int badRounds = 0;
        for (int round = 0; round < ROUNDS; round++) {
            @autoreleasepool {
                meet(2 * round + 1);
                for (int i = RESIZES - 1; i >= 0; i--) {
                    [window setFrame: NSMakeRect(100, 100, round == ROUNDS - 1 ? 300 + 20 * i : 200 + 20 * ((round + i) % 9),
                                                 HEIGHT)
                             display: YES];
                    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.002]];
                }
                __atomic_store_n(&resizing, round + 1, __ATOMIC_RELEASE);
                // The threads are at the end of their drawing or draw a last time; the background goes under what they
                // draw next.
                while (__atomic_load_n(&arrived, __ATOMIC_ACQUIRE) < 3 * (2 * round + 1) + 2)
                    usleep(50);
                [window display];
                meet(2 * round + 2);
                if (round == ROUNDS - 1) {
                    meet(2 * ROUNDS + 1);
                    [window display];
                    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1]];
                    meet(2 * ROUNDS + 2);
                    break;
                }
                while (__atomic_load_n(&drawn, __ATOMIC_ACQUIRE) < 2 * (round + 1))
                    usleep(50);
                NSBitmapImageRep *rep = picture();
                int wrong = 0;
                for (int right = 0; right < 2; right++) {
                    wrong += uneven(rep, right, found);
                    wrong += memcmp(found, expected[right], sizeof(found)) != 0;
                }
                if (wrong != 0 && badRounds++ < 5)
                    printf("round %d: %d wrong pixels\n", round, wrong);
            }
        }
        for (int i = 0; i < 2; i++)
            pthread_join(threads[i], NULL);
        printf("%s: %d of %d rounds have wrong pixels\n", badRounds ? "FAIL" : "ok", badRounds, ROUNDS - 1);
        printf("READY 300 %d scale %g\n", HEIGHT, [window backingScaleFactor]);
        fflush(stdout);
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: argc > 1 ? atof(argv[1]) : 0]];
        BOOL failed = badRounds != 0 || wrongPoints != 0;
        printf(failed ? "FAILED\n" : "ALL PASSED\n");
        return failed;
    }
}
