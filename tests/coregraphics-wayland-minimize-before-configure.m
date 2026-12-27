/*
 Copyright (C) 2026 Darling contributors

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window that is miniaturized right after it was ordered in, before the program has read the first answer of the
// compositor. Only that answer says whether the compositor minimizes windows (xdg_toplevel.wm_capabilities comes before
// the first configure), so the window gets the same state then as one that is miniaturized later. Which state that is
// depends on the compositor. Without AppKit: the program links only CoreGraphics and Foundation. Needs a Wayland
// compositor (WAYLAND_DISPLAY) with DARLING_APPKIT_BACKEND=wayland.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CGSWindow.h>
#include <stdio.h>

static int failures, configured, miniaturized;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static void record(CGSWindow *window, const CGSToplevelEvent *event, void *info) {
    configured += event->kind == kCGSToplevelEventConfigured;
    miniaturized += event->kind == kCGSToplevelEventMiniaturized;
}

static CGSWindow *showWindow(void) {
    CGSToplevelAttributes attributes = {.frame = {{100, 100}, {300, 200}}};
    CGSWindow *window = [_CGSNewToplevelWindow(&attributes) retain];
    [window setToplevelEventProc: record info: NULL];
    configured = miniaturized = 0;
    [window orderWindow: kCGSOrderIn relativeTo: nil];
    return window;
}

// Until the compositor's first answer, and then for what follows from it
static void listen(void) {
    for (int i = 0; i < 50 && configured == 0; i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.3, false);
}

int main(void) {
    @autoreleasepool {
        CGSWindow *window = showWindow();
        listen();
        expect(configured > 0, "the compositor answers");
        [window miniaturizeToplevel];
        listen();
        BOOL minimizes = [window toplevelIsMiniaturized];
        printf("a window that has its answer is %sminiaturized\n", minimizes ? "" : "not ");
        [window orderWindow: kCGSOrderOut relativeTo: nil];

        window = showWindow();
        expect([window miniaturizeToplevel] == kCGErrorSuccess, "a window without an answer is asked to miniaturize");
        expect(configured == 0 && ![window toplevelIsMiniaturized], "it is not miniaturized yet");
        listen();
        expect(configured > 0 && [window toplevelIsMiniaturized] == minimizes, "after the answer it is as the first one");
        expect(miniaturized == minimizes, "that is reported once");
        [window orderWindow: kCGSOrderOut relativeTo: nil];

        window = showWindow();
        [window miniaturizeToplevel];
        [window orderWindow: kCGSOrderOut relativeTo: nil];
        [window orderWindow: kCGSOrderIn relativeTo: nil];
        listen();
        expect(configured > 0 && ![window toplevelIsMiniaturized] && miniaturized == 0,
               "ordered out and in again before the answer: not miniaturized");
        [window orderWindow: kCGSOrderOut relativeTo: nil];

        window = showWindow();
        [window miniaturizeToplevel];
        [window deminiaturizeToplevel];
        listen();
        expect(configured > 0 && ![window toplevelIsMiniaturized] && miniaturized == 0,
               "deminiaturized before the answer: not miniaturized");
        [window orderWindow: kCGSOrderOut relativeTo: nil];
    }
    printf("%d failed\n", failures);
    return failures != 0;
}
