// CFLAGS: -framework AppKit -framework OpenGL
/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A thread draws into an NSOpenGLView and flushes, all under CGLLockContext, while the main thread gives the window other
// sizes, larger and smaller. The program must keep its connection to the compositor, and the thread must go on drawing.
// Prints PASS/FAIL lines. The time in seconds can be given as the argument (default 8).
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static NSOpenGLContext *context;
static volatile int stop, frames;

static void *draw(void *unused) {
    CGLContextObj cgl = [context CGLContextObj];
    while (!stop) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        CGLLockContext(cgl);
        [context makeCurrentContext];
        glClearColor(frames % 2, 0.5, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [context flushBuffer];
        frames++;
        [NSOpenGLContext clearCurrentContext];
        CGLUnlockContext(cgl);
        [pool drain];
        usleep(200);
    }
    return NULL;
}

@interface ThreadDrawnView : NSOpenGLView
@end
@implementation ThreadDrawnView
- (void) drawRect: (NSRect) rect {
}
- (void) update {
    CGLContextObj cgl = [[self openGLContext] CGLContextObj];
    CGLLockContext(cgl);
    [super update];
    CGLUnlockContext(cgl);
}
@end

static void run(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    double seconds = argc > 1 ? atof(argv[1]) : 8;
    [NSApplication sharedApplication];
    NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0};
    NSOpenGLPixelFormat *format = [[[NSOpenGLPixelFormat alloc] initWithAttributes: attributes] autorelease];
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                   styleMask: NSTitledWindowMask | NSResizableWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    ThreadDrawnView *view = [[[ThreadDrawnView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)
                                                       pixelFormat: format] autorelease];
    [window setContentView: view];
    [window makeKeyAndOrderFront: nil];
    context = [view openGLContext];
    GLint interval = 0;
    [context setValues: &interval forParameter: NSOpenGLCPSwapInterval];
    run(0.5);

    pthread_t thread;
    pthread_create(&thread, NULL, draw, NULL);
    int sizes = 0;
    for (NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds]; [end timeIntervalSinceNow] > 0; sizes++) {
        NSAutoreleasePool *inner = [NSAutoreleasePool new];
        [window setContentSize: NSMakeSize(200 + sizes * 73 % 400, 150 + sizes * 59 % 300)];
        run(sizes % 3 * 0.004);
        [inner drain];
    }
    [window setContentSize: NSMakeSize(320, 240)];
    run(0.5);
    int before = frames;
    run(0.5);
    int after = frames;
    stop = 1;
    pthread_join(thread, NULL);
    printf("%d sizes, %d frames\n", sizes, frames);
    BOOL drawing = after > before;
    printf("%s the thread still draws\n", drawing ? "PASS" : "FAIL");
    printf("%s\n", drawing ? "ALL PASSED" : "FAILED");
    [pool drain];
    return drawing ? 0 : 1;
}
