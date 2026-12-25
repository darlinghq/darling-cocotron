// CFLAGS: -framework Foundation -framework AppKit -framework OpenGL
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A thread that renders and calls -[NSOpenGLContext flushBuffer] while it holds a
// lock must not depend on the main thread: on macOS flushing from a secondary
// thread is supported as long as the application serializes use of the context.
// Here the main thread repeatedly waits for that lock, so a flush that needs the
// main thread to run deadlocks.

#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static volatile int frames, waits;

static void *render(void *arg) {
    NSOpenGLContext *context = arg;
    for (;;) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        pthread_mutex_lock(&lock);
        [context makeCurrentContext];
        glClearColor(0, 1, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [context flushBuffer];
        [NSOpenGLContext clearCurrentContext];
        frames++;
        // Keep the lock across several frames, as a renderer drawing several views does.
        if (frames % 20 == 0) {
            pthread_mutex_unlock(&lock);
            usleep(2000);
        } else {
            pthread_mutex_unlock(&lock);
        }
        [pool drain];
    }
    return NULL;
}

static void *watchdog(void *arg) {
    sleep(30);
    printf("FAIL: blocked after %d frames, %d main thread waits\n", frames, waits);
    fflush(stdout);
    _exit(1);
}

@interface Tester : NSObject
@end

@implementation Tester
- (void) tick: (NSTimer *) timer {
    pthread_mutex_lock(&lock);
    // Frames the main thread is busy for: the renderer must not need it.
    pthread_mutex_unlock(&lock);
    if (++waits == 100) {
        printf("%s: %d frames, %d main thread waits\n", frames > 100 ? "OK" : "FAIL", frames, waits);
        fflush(stdout);
        _exit(frames > 100 ? 0 : 1);
    }
}
@end

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSRect frame = NSMakeRect(100, 100, 300, 200);
    NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [window setContentView: view];
    [window makeKeyAndOrderFront: nil];

    NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0};
    NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes: attributes];
    NSOpenGLContext *context = [[NSOpenGLContext alloc] initWithFormat: format shareContext: nil];
    if (!context) {
        printf("FAIL: no OpenGL context\n");
        return 1;
    }
    [context setView: view];

    pthread_t thread, guard;
    pthread_create(&guard, NULL, watchdog, NULL);
    pthread_create(&thread, NULL, render, context);
    [NSTimer scheduledTimerWithTimeInterval: 0.05
                                     target: [Tester new]
                                   selector: @selector(tick:)
                                   userInfo: nil
                                    repeats: YES];
    [NSApp run];
    [pool drain];
    return 0;
}
