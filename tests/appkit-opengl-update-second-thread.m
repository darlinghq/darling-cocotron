/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A second thread draws an OpenGL view and calls -[NSOpenGLContext update], under CGLLockContext, while the main thread
// changes the size of the window. The view, the window and the native child window belong to the main thread, so:
// - the call does not touch the view on the second thread, and it returns although the main thread is busy;
// - the drawable gets the new size, and the second thread's viewport follows it (a view with
//   wantsBestResolutionOpenGLSurface), with the context current on that thread all the time;
// - 400 changes of the size, with an update for each frame, do not end the program.
// Programs built with the macOS 10.15 SDK or later are stopped by macOS for such a call; older ones may make it.
// Not run on macOS.
#define GL_SILENCE_DEPRECATION
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#include <OpenGL/OpenGL.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

static NSOpenGLContext *context;
static volatile int stop, frames, returned, askedOnOtherThread, watching;
static volatile int viewport[2];
static int passed, failed;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    ok ? passed++ : failed++;
}

@interface WatchedView : NSView
@end
@implementation WatchedView
- (NSRect)convertRect:(NSRect)rect toView:(NSView *)view {
    if (watching && ![NSThread isMainThread])
        askedOnOtherThread++;
    return [super convertRect:rect toView:view];
}
@end

static void *draw(void *unused) {
    @autoreleasepool {
        CGLContextObj cgl = [context CGLContextObj];
        [context makeCurrentContext];
        while (!stop) {
            @autoreleasepool {
                CGLLockContext(cgl);
                [context update];
                returned = 1;
                glClearColor(frames & 1, 0, 1, 1);
                glClear(GL_COLOR_BUFFER_BIT);
                [context flushBuffer];
                GLint box[4];
                glGetIntegerv(GL_VIEWPORT, box);
                viewport[0] = box[2];
                viewport[1] = box[3];
                CGLUnlockContext(cgl);
                frames++;
                if (frames % 7 == 0)
                    usleep(random() % 4000);
            }
        }
        [NSOpenGLContext clearCurrentContext];
    }
    return NULL;
}

static void run(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 400, 300)
                                                       styleMask:NSWindowStyleMaskBorderless
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
        WatchedView *view = [[WatchedView alloc] initWithFrame:NSMakeRect(20, 0, 380, 300)];
        [view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [view setWantsBestResolutionOpenGLSurface:YES];
        [content addSubview:view];
        [window setContentView:content];
        [window orderFront:nil];
        run(0.5);

        NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0};
        NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes:attributes];
        context = [[NSOpenGLContext alloc] initWithFormat:format shareContext:nil];
        [context setView:view];
        [context makeCurrentContext];
        printf("renderer %s\n", glGetString(GL_RENDERER));
        [context flushBuffer];
        [NSOpenGLContext clearCurrentContext];

        watching = 1;
        pthread_t thread;
        pthread_create(&thread, NULL, draw, NULL);
        for (int i = 0; i < 200 && !returned; i++)
            usleep(10000); // the main thread does not get to its run loop
        expect(returned, "update on a second thread returns while the main thread is busy");
        expect(askedOnOtherThread == 0, "the view is not asked for its place on the second thread");

        [window setFrame:NSMakeRect(100, 100, 300, 200) display:YES];
        run(1);
        NSSize pixels = [view convertRectToBacking:[view bounds]].size;
        printf("viewport %d x %d, view %g x %g pixels\n", viewport[0], viewport[1], pixels.width, pixels.height);
        expect(viewport[0] == (int)pixels.width && viewport[1] == (int)pixels.height,
              "the viewport of the second thread follows the new size of the drawable");

        int before = frames;
        for (int i = 0; i < 400; i++) {
            NSRect frame = [window frame];
            CGFloat width = 60 + random() % 400, height = 40 + random() % 300;
            [window setFrame:NSMakeRect(NSMinX(frame), NSMaxY(frame) - height, width, height) display:random() % 3 != 0];
            run((random() % 40) / 1000.);
        }
        expect(frames - before > 100, "the second thread drew while the window changed its size 400 times");

        stop = 1;
        run(0.3); // the thread may wait for the main thread
        pthread_join(thread, NULL);
        printf("%s: %d checks, %d failed\n", failed ? "FAIL" : "PASS", passed + failed, failed);
    }
    return failed != 0;
}
