/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A program with a window that runs for <seconds> (the first argument) and keeps listing the windows of all
// clients, printing READY first. Run through
// appkit-x11-active-window-gone.sh, which destroys other clients' focused windows meanwhile and checks that the
// X server reported no error to this program.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 120)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window orderFront: nil];
        printf("READY\n");
        fflush(stdout);
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow: argc > 1 ? atof(argv[1]) : 8];
        while ([end timeIntervalSinceNow] > 0) {
            @autoreleasepool {
                [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
                [(NSArray *) CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID) release];
            }
        }
        printf("DONE\n");
    }
    return 0;
}
