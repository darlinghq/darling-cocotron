/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window that sets its own, larger size after the compositor tiled it, for appkit-wayland-tiled-app-size.sh.
// The titled window "tile-win" starts with content 300x200. The program polls the directory it is given for the
// file go: it then sets the window's frame to 900x700 (GoPro Player sizes its window to its video once that has
// loaded, whatever the compositor made of it). It prints READY, then "frame <width> <height>" whenever the window's
// frame size changes, "STEP" after it handled go, and exits when the file done appears or after <seconds> (default 120).
// The file "mode" in the directory, if there is one, makes the window or the program behave differently:
//   fixed   the window cannot be resized: it keeps the size its application sets, tiled or not
//   insist  the program sets 900x700 again whenever the window's size changes (an application that lays itself
//           out in -windowDidResize:), and must not keep the window resizing for ever
//   settle  the program sets 900x700, then the size the window had: the window's size is the same as before
// It prints "resize" for each NSWindowDidResizeNotification.
//   appkit-wayland-tiled-app-size <directory> [seconds]
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <stdio.h>
#include <stdlib.h>

static BOOL insisting; // set when the program has chosen its size

@interface Insister : NSObject
@property(assign) NSWindow *window;
@end

@implementation Insister
- (void) windowDidResize: (NSNotification *) notification {
    printf("resize\n");
    NSRect frame = [_window frame];
    if (insisting && _window != nil && !NSEqualSizes(frame.size, NSMakeSize(900, 700))) {
        frame.size = NSMakeSize(900, 700);
        [_window setFrame: frame display: YES];
    }
}
@end

@interface Counter : NSObject
@end

@implementation Counter
- (void) windowDidResize: (NSNotification *) notification {
    printf("resize\n");
}
@end

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSString *directory = argc > 1 ? [NSString stringWithUTF8String: argv[1]] : @"/tmp";
        TestIgnoreArgumentWords();
        [NSApp finishLaunching];

        NSString *mode = [NSString stringWithContentsOfFile: [directory stringByAppendingString: @"/mode"]
                                                   encoding: NSUTF8StringEncoding error: NULL];
        mode = [mode stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
        if (![mode isEqualToString: @"fixed"])
            style |= NSWindowStyleMaskResizable;
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                                  styleMask: style
                                                    backing: NSBackingStoreBuffered
                                                      defer: NO];
        [w setTitle: @"tile-win"];
        [w setReleasedWhenClosed: NO];
        id observer = [mode isEqualToString: @"insist"] ? [[Insister alloc] init] : [[Counter alloc] init];
        if ([mode isEqualToString: @"insist"])
            [observer setWindow: w];
        [[NSNotificationCenter defaultCenter] addObserver: observer selector: @selector(windowDidResize:)
                                                     name: NSWindowDidResizeNotification object: w];
        [w orderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        printf("READY\n");

        NSSize last = NSZeroSize;
        BOOL stepped = NO;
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
            if (!stepped && [[NSFileManager defaultManager] fileExistsAtPath: [directory stringByAppendingString: @"/go"]]) {
                stepped = YES;
                insisting = YES;
                NSRect frame = [w frame];
                NSSize before = frame.size;
                frame.size = NSMakeSize(900, 700);
                [w setFrame: frame display: YES];
                if ([mode isEqualToString: @"settle"]) {
                    frame.size = before;
                    [w setFrame: frame display: YES];
                }
                printf("STEP\n");
            }
            if ([[NSFileManager defaultManager] fileExistsAtPath: [directory stringByAppendingString: @"/done"]])
                break;
        }
    }
    return 0;
}
