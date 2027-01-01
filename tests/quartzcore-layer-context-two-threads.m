/*
 * OpenGL does not allow two threads to use one context at the same time. Two threads can display a view with layers: while one
 * is in the middle of a frame, the other must neither draw into the layer context nor swap its buffers, and must not wait
 * either. What it wanted to show is drawn and shown soon after, also when nobody displays the view again. That holds too for
 * a view that is displayed from inside a swap. A swap without a new frame would show an old buffer, and an exception from
 * inside a swap must not keep the view from being drawn later.
 *
 * Copyright (C) 2026 Darling contributors
 *
 * Needs a window server (X11 or Wayland) and shows a window.
 */
#import <AppKit/AppKit.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CATransaction.h>
#import <OpenGL/gl.h>
#import <objc/runtime.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>

static dispatch_semaphore_t inFrame, goOn;
static _Atomic(pthread_t) drawing; // the thread that is held in the middle of its frame
static atomic_int swapsMeanwhile, framesMeanwhile, swapsOnMain, swaps, frames;
static void (^inSwap)(void); // run once, in the next swap
static int failures;
static IMP drawTree, swapped;

#define CHECK(ok, ...)                                                                                                             \
    do {                                                                                                                           \
        BOOL ok_ = (ok);                                                                                                           \
        printf(ok_ ? "PASS: " : "FAIL: ");                                                                                         \
        printf(__VA_ARGS__);                                                                                                       \
        printf("\n");                                                                                                              \
        failures += !ok_;                                                                                                          \
    } while (0)

static BOOL anotherThreadDraws(void) {
    pthread_t thread = atomic_load(&drawing);
    return thread != NULL && thread != pthread_self();
}

static void hookedDrawTree(id self, SEL command, CALayer *layer) {
    frames++;
    framesMeanwhile += anotherThreadDraws();
    ((void (*)(id, SEL, CALayer *)) drawTree)(self, command, layer);
}

// The layer context sends this after each swap.
static void hookedFlush(id self, SEL command) {
    swapsMeanwhile += anotherThreadDraws();
    swapsOnMain += pthread_main_np();
    swaps++;
    ((void (*)(id, SEL)) swapped)(self, command);
    void (^block)(void) = inSwap;
    inSwap = nil;
    if (block)
        block();
}

CGLError CGLContextMakeCurrentAndAttachToWindow(CGLContextObj context, void *window);

// The green in the middle of the frame that the next swap shows.
static int greenOfNextSwap(CALayerContext *context) {
    unsigned char pixel[4] = {0};
    void *window = *(void **) ((char *) context + ivar_getOffset(class_getInstanceVariable([CALayerContext class], "_cglWindow")));
    CGLContextMakeCurrentAndAttachToWindow([context glContext], window);
    glReadBuffer(GL_BACK);
    glReadPixels(50, 50, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    static BOOL told;
    if (!told)
        printf("GL_RENDERER %s\n", glGetString(GL_RENDERER));
    told = YES;
    CGLSetCurrentContext(NULL);
    return pixel[1];
}

static void setColor(NSView *view, CGFloat red, CGFloat green) {
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    [[view layer] setBackgroundColor: [[NSColor colorWithDeviceRed: red green: green blue: 0 alpha: 1] CGColor]];
    [CATransaction commit];
}

@interface HeldLayer : CALayer
@end

@implementation HeldLayer
- (void) drawInContext: (CGContextRef) context {
    if (pthread_main_np())
        return;
    atomic_store(&drawing, pthread_self());
    dispatch_semaphore_signal(inFrame);
    dispatch_semaphore_wait(goOn, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
    atomic_store(&drawing, NULL);
}
@end

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES]))
        [NSApp sendEvent: event];
}

static void *display(void *view) {
    @autoreleasepool {
        [(NSView *) view display];
    }
    return NULL;
}

static void *render(void *context) {
    [(CALayerContext *) context render];
    return NULL;
}

static void *flush(void *context) {
    [(CALayerContext *) context flush];
    return NULL;
}

static void onAnotherThread(void *(*function)(void *), id argument) {
    pthread_t thread;
    pthread_create(&thread, NULL, function, argument);
    pthread_join(thread, NULL);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];
        [NSThread detachNewThreadSelector: @selector(self) toTarget: [NSObject class] withObject: nil];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *view = [window contentView];
        [view setWantsLayer: YES];
        [window orderFrontRegardless];
        run(1);

        Method method = class_getInstanceMethod([CALayerContext class], @selector(renderLayerTree:));
        drawTree = method_setImplementation(method, (IMP) hookedDrawTree);
        CALayerContext *context = [[view layer] performSelector: @selector(_context)];
        method = class_getInstanceMethod(object_getClass([context subwindow]), @selector(flush));
        swapped = method_setImplementation(method, (IMP) hookedFlush);
        for (int i = 0; i < 10; i++) {
            inFrame = dispatch_semaphore_create(0); // new ones: a round that ran out of time leaves a signal behind
            goOn = dispatch_semaphore_create(0);
            HeldLayer *layer = [HeldLayer layer];
            [CATransaction begin];
            [CATransaction setDisableActions: YES];
            [layer setFrame: CGRectMake(0, 0, 20, 20)];
            [[view layer] addSublayer: layer];
            [CATransaction commit];
            [layer setNeedsDisplay];
            pthread_t thread;
            pthread_create(&thread, NULL, display, view);
            if (dispatch_semaphore_wait(inFrame, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0) {
                CHECK(NO, "the other thread draws the layer");
                break;
            }
            double start = CFAbsoluteTimeGetCurrent();
            [view display];
            double took = CFAbsoluteTimeGetCurrent() - start;
            dispatch_semaphore_signal(goOn);
            pthread_join(thread, NULL);
            int before = swapsOnMain;
            run(0.2);
            if (i == 0 || took >= 1 || swapsOnMain == before) {
                CHECK(took < 1, "the main thread does not wait for the frame of the other thread, %.0f ms", took * 1000);
                CHECK(swapsOnMain > before, "what it wanted to show is shown after that");
            }
            [layer removeFromSuperlayer];
            dispatch_release(inFrame);
            dispatch_release(goOn);
        }
        CHECK(framesMeanwhile == 0, "no frame is drawn in the middle of one of another thread, %d", framesMeanwhile);
        CHECK(swapsMeanwhile == 0, "no swap in the middle of a frame of another thread, %d", swapsMeanwhile);

        setColor(view, 1, 0);
        for (int i = 0; i < 5; i++)
            [view display];
        run(0.5);
        setColor(view, 0, 1);
        onAnotherThread(render, context);
        [context render];
        int first = greenOfNextSwap(context);
        onAnotherThread(flush, context);
        int second = greenOfNextSwap(context), before = swaps;
        [context flush];
        CHECK(first == 255, "the frame of two threads has the new color, green %d", first);
        CHECK(swaps == before || second == 255, "the second swap after it shows no old buffer, swaps %d, green %d", swaps - before,
              second);

        run(0.5); // the timer has stopped
        __block int begun = -1;
        inSwap = ^{
            begun = frames;
            [view display];
        };
        [view display];
        run(0.3);
        CHECK(begun >= 0 && frames > begun, "a view displayed from inside a swap is drawn, %d", frames - begun);

        run(0.5);
        inSwap = ^{
            [NSException raise: NSGenericException format: @"from inside a swap"];
        };
        BOOL caught = NO;
        @try {
            [view display];
        } @catch (NSException *exception) {
            caught = YES;
        }
        before = swaps;
        [view display];
        CHECK(caught && swaps > before, "after an exception from inside a swap the view is shown again, %d", swaps - before);
        printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
        fflush(stdout);
        _exit(failures != 0);
    }
}
