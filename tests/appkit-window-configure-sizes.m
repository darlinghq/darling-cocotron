/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window that changes its own size as the menu strip comes and goes, for the compositor to constrain or
// resize, for appkit-window-configure-sizes-wayland.sh. The titled window "cfg-win" has content 300x200 and
// starts with an invisible title bar (no strip). The program polls the directory it is given for files go-1,
// go-2, ...: an odd one makes the title bar visible (the window carries the strip, which makes the frame as much taller as
// the strip is high), an even
// one invisible again. It prints READY, then "STRIP <height>" (the height of the strip AppKit gives a window, in points),
// then "frame <width> <height>" whenever the window's frame size changes,
// "STEP <n>" after it handled go-<n>, and exits when the file done appears or after <seconds> (default 120).
//   appkit-window-configure-sizes <directory> [seconds]
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <stdio.h>
#include <stdlib.h>
#include <objc/message.h>

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSString *directory = argc > 1 ? [NSString stringWithUTF8String: argv[1]] : @"/tmp";
        NSMenu *main = [[NSMenu alloc] initWithTitle: @"Main"];
        NSMenuItem *top = [main addItemWithTitle: @"Test" action: nil keyEquivalent: @""];
        [top setSubmenu: [[NSMenu alloc] initWithTitle: @"Test"]];
        [NSApp setMainMenu: main];
        TestIgnoreArgumentWords();
        [NSApp finishLaunching];

        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                                  styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskResizable
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [w setTitle: @"cfg-win"];
        [w setReleasedWhenClosed: NO];
        [w setTitlebarAppearsTransparent: YES];
        [w setTitleVisibility: NSWindowTitleHidden];
        for (NSWindowButton b = NSWindowCloseButton; b <= NSWindowZoomButton; b++)
            [[w standardWindowButton: b] setHidden: YES];
        [w orderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        printf("READY\n");
        // The strip is NSMainMenuView's height: a window's frame is as much taller when the strip is in it.
        Class stripClass = NSClassFromString(@"NSMainMenuView");
        printf("STRIP %g\n", stripClass != Nil ? (double) ((CGFloat (*)(Class, SEL)) objc_msgSend)(stripClass, @selector(menuHeight)) : 0.0);

        NSSize last = NSZeroSize;
        int step = 0;
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: argc > 2 ? atof(argv[2]) : 120];
        while ([until timeIntervalSinceNow] > 0) {
            NSEvent *e = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
            if (e)
                [NSApp sendEvent: e];
            NSSize size = [w frame].size;
            if (!NSEqualSizes(size, last)) {
                last = size;
                printf("frame %g %g\n", size.width, size.height);
            }
            NSString *next = [directory stringByAppendingFormat: @"/go-%d", step + 1];
            if ([[NSFileManager defaultManager] fileExistsAtPath: next]) {
                step++;
                [w setTitlebarAppearsTransparent: step % 2 == 0];
                printf("STEP %d\n", step);
            }
            if ([[NSFileManager defaultManager] fileExistsAtPath: [directory stringByAppendingString: @"/done"]])
                break;
        }
    }
    return 0;
}
