/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -fno-objc-arc -framework AppKit
//
// An application-defined event with a window number goes to that window, which has no use for it and
// says nothing about it. Older versions of Makepad post one with the window number 1 five times a second
// to wake up their event loop.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

@interface CountingWindow : NSWindow {
@public
    int received;
}
@end

@implementation CountingWindow
- (void)sendEvent:(NSEvent *)event
{
    if ([event type] == NSEventTypeApplicationDefined && [event subtype] == 7)
        ++received;
    [super sendEvent:event];
}
@end

static int failures;
static void expect(BOOL ok, const char *what)
{
    if (!ok)
        ++failures;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        CountingWindow *window = [[CountingWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100)
                                                                   styleMask:NSWindowStyleMaskTitled
                                                                     backing:NSBackingStoreBuffered
                                                                       defer:NO];
        [window setReleasedWhenClosed:NO];
        [window orderFront:nil];
        NSEvent *event = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                            location:NSZeroPoint
                                       modifierFlags:0
                                           timestamp:0
                                        windowNumber:[window windowNumber]
                                             context:nil
                                             subtype:7
                                               data1:0
                                               data2:0];

        char path[] = "/tmp/application-defined-event.XXXXXX";
        int file = mkstemp(path);
        int saved = dup(STDERR_FILENO);
        if (file < 0 || saved < 0 || dup2(file, STDERR_FILENO) < 0) {
            printf("FAIL cannot redirect stderr\n");
            return 1;
        }
        [NSApp sendEvent:event];
        fflush(stderr);
        dup2(saved, STDERR_FILENO);

        char text[4096];
        ssize_t length = pread(file, text, sizeof(text) - 1, 0);
        text[length > 0 ? length : 0] = 0;
        unlink(path);
        if (length > 0)
            printf("stderr: %s\n", text);
        expect(window->received == 1, "the window receives the event once");
        expect(strstr(text, "sendEvent:") == NULL, "the window does not report it as unimplemented");
        [window close];
    }
    printf(failures ? "FAILED\n" : "OK\n");
    return failures ? 1 : 0;
}
