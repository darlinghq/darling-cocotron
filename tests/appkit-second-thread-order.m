// CFLAGS: -framework AppKit -framework Foundation -framework CoreGraphics -framework OpenGL
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A second thread orders windows out and in, or closes them, while the main thread runs its event loop (or waits for the
// thread): a plain window,
// one that is ordered out again before the window system has answered, a fullscreen one, a child window, a pop-up level
// window, and an OpenGL window that a third thread draws to. The program lives on, -isVisible and the window number
// answer right after each call, and the window server lists what is shown. Prints PASS/FAIL lines.
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static void run(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [pool drain];
    }
}

enum Action { Reorder, ShowHideShow, Close };

struct work {
    NSWindow *window;
    enum Action action;
    volatile int done, wrong;
};

static void ordered(struct work *work, BOOL visible, NSInteger number) {
    if ([work->window isVisible] != visible || (visible && [work->window windowNumber] != number))
        work->wrong++;
}

static void *order(void *info) {
    struct work *work = info;
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSWindow *window = work->window;
    NSInteger number = [window windowNumber];
    switch (work->action) {
    case Reorder:
        [window orderOut: nil];
        ordered(work, NO, number);
        [window orderFront: nil];
        ordered(work, YES, number);
        break;
    case ShowHideShow:
        [window orderFront: nil];
        number = [window windowNumber];
        ordered(work, YES, number);
        [window orderOut: nil];
        ordered(work, NO, number);
        [window orderFront: nil];
        ordered(work, YES, number);
        break;
    case Close:
        [window close];
        ordered(work, NO, number);
        break;
    }
    [pool drain];
    work->done = 1;
    return NULL;
}

// The action on a thread of its own, while the main thread runs the event loop. Returns the count of wrong answers.
static int beside(NSWindow *window, enum Action action) {
    struct work work = {window, action, 0, 0};
    pthread_t thread;
    pthread_create(&thread, NULL, order, &work);
    while (!work.done)
        run(0.005);
    pthread_join(thread, NULL);
    run(0.02);
    return work.wrong;
}

static BOOL listed(NSWindow *window) {
    for (int i = 0; i < 100; i++) {
        CFArrayRef list = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
        BOOL found = NO;
        for (NSDictionary *entry in (NSArray *) list)
            if ([[entry objectForKey: (NSString *) kCGWindowNumber] integerValue] == [window windowNumber])
                found = YES;
        if (list != NULL)
            CFRelease(list);
        if (found)
            return YES;
        run(0.02);
    }
    return NO;
}

static NSWindow *make(NSString *title, CGFloat x, NSUInteger style) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 200, 320, 240)
                                                   styleMask: style
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setTitle: title];
    [window setReleasedWhenClosed: NO];
    return window;
}

static volatile int stopDrawing, frames;
static NSOpenGLContext *context;

static void *draw(void *unused) {
    CGLContextObj cgl = [context CGLContextObj];
    while (!stopDrawing) {
        CGLLockContext(cgl);
        [context makeCurrentContext];
        glClearColor(0, 1, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [context flushBuffer];
        CGLUnlockContext(cgl);
        frames++;
        usleep(2000);
    }
    return NULL;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSUInteger titled = NSTitledWindowMask | NSResizableWindowMask | NSClosableWindowMask;
    int wrong = 0;

    NSWindow *plain = make(@"second-thread-plain", 50, titled);
    [plain setContentMinSize: NSMakeSize(200, 150)];
    [plain makeKeyAndOrderFront: nil];
    run(0.5);
    for (int i = 0; i < 40; i++) {
        wrong += beside(plain, Reorder);
        [plain setContentSize: NSMakeSize(320 + i, 240)];
        [plain setTitle: [NSString stringWithFormat: @"second-thread-plain %d", i]];
    }
    expect(wrong == 0, "a window ordered out and in by a thread answers at once");
    expect(listed(plain), "it is listed on screen");

    // The main thread does not run its loop while it waits for the thread: the calls still return, in order.
    struct work joined = {plain, Reorder, 0, 0};
    pthread_t waited;
    NSDate *start = [NSDate date];
    for (int i = 0; i < 3; i++) {
        pthread_create(&waited, NULL, order, &joined);
        pthread_join(waited, NULL);
    }
    expect(joined.wrong == 0 && -[start timeIntervalSinceNow] < 10, "a thread orders while the main thread waits for it");
    run(0.3);
    expect(listed(plain), "the window is listed on screen after that");

    wrong = 0;
    for (int i = 0; i < 15; i++) {
        NSWindow *window = make(@"second-thread-first", 100, titled);
        wrong += beside(window, ShowHideShow);
        if (i == 14)
            expect(listed(window), "a window first shown by a thread is listed on screen");
        [window close];
        [window release];
        run(0.02);
    }
    expect(wrong == 0, "a window ordered out before the window system answered");

    wrong = 0;
    for (int i = 0; i < 20; i++) {
        NSWindow *window = make(@"second-thread-close", 150, titled);
        [window orderFront: nil];
        run(i % 2 ? 0 : 0.05);
        wrong += beside(window, Close);
        [window release];
        run(0.02);
    }
    expect(wrong == 0, "windows closed by a thread");

    wrong = 0;
    NSWindow *full = make(@"second-thread-full", 50, titled);
    [full setCollectionBehavior: NSWindowCollectionBehaviorFullScreenPrimary];
    [full makeKeyAndOrderFront: nil];
    run(0.3);
    [full toggleFullScreen: nil];
    run(1.5);
    for (int i = 0; i < 6; i++)
        wrong += beside(full, Reorder);
    expect(wrong == 0 && listed(full), "a fullscreen window");
    [full toggleFullScreen: nil];
    run(1.5);
    [full close];
    run(0.3);

    wrong = 0;
    NSWindow *child = make(@"second-thread-child", 400, NSBorderlessWindowMask);
    [plain addChildWindow: child ordered: NSWindowAbove];
    [child orderFront: nil];
    run(0.3);
    for (int i = 0; i < 15; i++)
        wrong += beside(child, Reorder);
    expect(wrong == 0 && listed(child), "a child window");
    for (int i = 0; i < 15; i++)
        wrong += beside(plain, Reorder);
    expect(wrong == 0 && listed(plain), "the parent of a child window");
    [plain removeChildWindow: child];
    [child close];
    run(0.2);

    wrong = 0;
    NSWindow *popup = make(@"second-thread-popup", 120, NSBorderlessWindowMask);
    [popup setLevel: NSPopUpMenuWindowLevel];
    [popup orderFront: nil];
    run(0.3);
    for (int i = 0; i < 20; i++)
        wrong += beside(popup, Reorder);
    expect(wrong == 0 && listed(popup), "a window of the pop-up level");
    [popup close];
    run(0.2);

    wrong = 0;
    NSWindow *gl = make(@"second-thread-gl", 450, titled);
    NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: NSMakeRect(0, 0, 320, 240)
                                                 pixelFormat: [NSOpenGLView defaultPixelFormat]];
    [gl setContentView: view];
    context = [view openGLContext];
    [gl makeKeyAndOrderFront: nil];
    [view display];
    run(0.5);
    pthread_t drawing;
    pthread_create(&drawing, NULL, draw, NULL);
    for (int i = 0; i < 20; i++) {
        wrong += beside(gl, Reorder);
        [gl setContentSize: NSMakeSize(320 + 5 * i, 240)];
    }
    int before = frames;
    run(0.5);
    expect(wrong == 0 && listed(gl), "an OpenGL window that a third thread draws to");
    expect(frames > before, "the drawing thread still draws");
    stopDrawing = 1;
    pthread_join(drawing, NULL);

    printf("%s\n", failures ? "FAIL" : "ALL PASS");
    [pool drain];
    return failures != 0;
}
