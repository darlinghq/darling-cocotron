/*
 * Copyright (C) 2026 Darling Developers
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */
// Two OpenGL subwindows on one Wayland window: a clipped view rendering on a
// CVDisplayLink thread (top half green, clipped bottom half red) alongside a
// main-thread view flushing every ~16ms. Run with WAYLAND_DEBUG=client and check
// the trace with tests/subwindow-viewport-steady-source-wire.py: sibling parent
// commits must never apply a cached wp_viewport.set_source(-1), and steady-state
// swaps must not emit trailing set_source(-1).
#import <AppKit/AppKit.h>
#import <CoreVideo/CoreVideo.h>
#import <OpenGL/gl.h>
#include <OpenGL/OpenGL.h>
#include <stdio.h>
#include <stdlib.h>

static NSOpenGLView *glView;
static NSOpenGLView *barView;
static NSOpenGLContext *glContext;
static NSOpenGLContext *barContext;
static volatile int frames, flushed, mainTicks;

static void drawClippedHalfColors(NSOpenGLView *view, NSOpenGLContext *ctx) {
    [ctx makeCurrentContext];
    NSRect backing = [view convertRectToBacking:[view bounds]];
    GLsizei bw = (GLsizei)backing.size.width;
    GLsizei bh = (GLsizei)backing.size.height;
    GLsizei half = bh / 2;
    glViewport(0, 0, bw, bh);
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, 0, bw, half);
    glClearColor(1.0f, 0.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    glScissor(0, half, bw, bh - half);
    glClearColor(0.0f, 1.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    glDisable(GL_SCISSOR_TEST);
    [ctx flushBuffer];
}

static CVReturn linkCallback(CVDisplayLinkRef link, const CVTimeStamp *now, const CVTimeStamp *out,
                             CVOptionFlags flagsIn, CVOptionFlags *flagsOut, void *info) {
    @autoreleasepool {
        CGLContextObj cgl = [glContext CGLContextObj];
        CGLLockContext(cgl);
        drawClippedHalfColors(glView, glContext);
        if (CGLGetCurrentContext() == cgl)
            flushed++;
        CGLUnlockContext(cgl);
        frames++;
    }
    return kCVReturnSuccess;
}

@interface BarDriver : NSObject
@end
@implementation BarDriver
- (void)tick:(NSTimer *)timer {
    @autoreleasepool {
        CGLContextObj cgl = [barContext CGLContextObj];
        CGLLockContext(cgl);
        [barContext makeCurrentContext];
        glClearColor(0.0f, 0.0f, 1.0f, 1.0f);
        glClear(GL_COLOR_BUFFER_BIT);
        [barContext flushBuffer];
        CGLUnlockContext(cgl);
        mainTicks++;
    }
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSOpenGLPixelFormatAttribute attrs[] = {
            NSOpenGLPFADoubleBuffer,
            NSOpenGLPFAColorSize, 24,
            0
        };
        NSOpenGLPixelFormat *pf = [[NSOpenGLPixelFormat alloc] initWithAttributes:attrs];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 621, 728)
                                                       styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                         backing:NSBackingStoreBuffered
                                                           defer:NO];
        [window setTitle:@"subwindow-viewport-steady-source"];
        NSView *content = [window contentView];

        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 44, 621, 344)];
        glView = [[NSOpenGLView alloc] initWithFrame:NSMakeRect(0, 0, 621, 688) pixelFormat:pf];
        [scroll setDocumentView:glView];
        [[scroll contentView] scrollToPoint:NSMakePoint(0, 344)];
        [scroll reflectScrolledClipView:[scroll contentView]];
        [content addSubview:scroll];

        barView = [[NSOpenGLView alloc] initWithFrame:NSMakeRect(0, 0, 621, 40) pixelFormat:pf];
        [content addSubview:barView];

        [window makeKeyAndOrderFront:nil];
        glContext = [glView openGLContext];
        barContext = [barView openGLContext];

        for (int i = 0; i < 20; i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];

        printf("READY\n");
        fflush(stdout);

        CVDisplayLinkRef link;
        CVDisplayLinkCreateWithActiveCGDisplays(&link);
        CVDisplayLinkSetOutputCallback(link, linkCallback, NULL);
        CVDisplayLinkStart(link);

        BarDriver *driver = [BarDriver new];
        NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.016 target:driver selector:@selector(tick:) userInfo:nil repeats:YES];

        for (int i = 0; i < 120 && (flushed < 45 || mainTicks < 45); i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];

        [timer invalidate];
        CVDisplayLinkStop(link);
        CVDisplayLinkRelease(link);

        int failures = 0;
        printf("frames=%d flushed=%d mainTicks=%d\n", frames, flushed, mainTicks);
        if (flushed < 20) {
            fprintf(stderr, "FAIL: off-thread flushed %d frames (< 20)\n", flushed);
            failures++;
        }
        if (mainTicks < 20) {
            fprintf(stderr, "FAIL: main thread ticked %d times (< 20)\n", mainTicks);
            failures++;
        }
        puts(failures ? "FAIL" : "PASS");
        fflush(stdout);
        return failures ? 1 : 0;
    }
}
