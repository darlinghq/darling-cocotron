/*
 Copyright (C) 2027 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Contract: closing or ordering out the last window of an application does not activate another application that has a
// window: it stays the active one until another is activated. The program starts itself a second time as that other
// application, and uses real windows and focus. Same result on macOS 10.14.4. Prints the events and PASS or FAIL. Needs a window server.
#import <AppKit/AppKit.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

static int failures;
static BOOL isOther;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static void say(const char *what) {
    struct timeval now;

    gettimeofday(&now, NULL);
    fprintf(isOther ? stderr : stdout, "%ld.%03d %s: %s, active=%d\n", (long) (now.tv_sec % 1000),
            (int) (now.tv_usec / 1000), isOther ? "other" : "tested", what, (int) [NSApp isActive]);
    fflush(stdout);
}

@interface Events : NSObject
@end

@implementation Events
- (void) note: (NSNotification *) notification {
    say([[notification name] UTF8String]);
}
@end

static void spin(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];

    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                            untilDate: end
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static NSWindow *makeWindow(CGFloat x) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 300, 200, 100)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    return window;
}

static void start(void) {
    static Events *events;

    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
    events = [[Events alloc] init];
    for (NSString *name in [NSArray arrayWithObjects: NSApplicationDidBecomeActiveNotification,
                                    NSApplicationDidResignActiveNotification, NSWindowDidBecomeKeyNotification,
                                    NSWindowDidResignKeyNotification, nil])
        [[NSNotificationCenter defaultCenter] addObserver: events selector: @selector(note:) name: name object: nil];
    // An application has a main menu; where its windows can carry it, the bar at the top takes it when the last one goes.
    NSMenu *menu = [[NSMenu alloc] init];
    NSMenuItem *item = [menu addItemWithTitle: @"" action: NULL keyEquivalent: @""];
    [item setSubmenu: [[NSMenu alloc] initWithTitle: @"Test"]];
    [[item submenu] addItemWithTitle: @"Quit" action: @selector(terminate:) keyEquivalent: @"q"];
    [NSApp setMainMenu: menu];
    [NSApp finishLaunching];
    [NSApp activateIgnoringOtherApps: YES];
    spin(0.5);
}

static void waitForKey(NSWindow *window) {
    for (int i = 0; i < 50 && !([window isKeyWindow] && [NSApp isActive]); i++)
        spin(0.1);
    // the window system reports the focus after its own pass
    spin(0.5);
}

static void checkStillActive(const char *after) {
    say(after);
    CHECK([NSApp isActive], "resigned %s", after);
    CHECK([[[NSWorkspace sharedWorkspace] frontmostApplication] processIdentifier] == getpid(),
          "not the frontmost application %s", after);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        if (argc > 1 && strcmp(argv[1], "other") == 0) {
            isOther = YES;
            start();
            NSWindow *window = makeWindow(500);
            [window setTitle: @"close-keeps-other"];
            [window makeKeyAndOrderFront: nil];
            waitForKey(window);
            printf("up\n");
            // activates itself when a byte arrives; the tested process ends this one
            fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK);
            for (int i = 0; i < 600; i++) {
                char byte;

                if (read(STDIN_FILENO, &byte, 1) == 1)
                    [NSApp activateIgnoringOtherApps: YES];
                spin(0.1);
            }
            return 0;
        }

        NSTask *other = [[NSTask alloc] init];
        NSPipe *pipe = [NSPipe pipe];
        [other setLaunchPath: [NSString stringWithUTF8String: argv[0]]];
        [other setArguments: [NSArray arrayWithObject: @"other"]];
        [other setStandardOutput: pipe];
        NSPipe *commands = [NSPipe pipe];
        [other setStandardInput: commands];
        [other launch];
        CHECK([[[pipe fileHandleForReading] availableData] length] > 0, "the other application did not come up");

        start();

        NSWindow *window = makeWindow(100);
        [window makeKeyAndOrderFront: nil];
        waitForKey(window);
        CHECK([NSApp isActive] && [window isKeyWindow], "no focus to begin with");
        say("closing the last window");
        [window close];
        spin(1.5);
        checkStillActive("after the last window closed");

        // A window opened now has the focus, as the application is still the active one.
        window = makeWindow(100);
        [window makeKeyAndOrderFront: nil];
        waitForKey(window);
        CHECK([NSApp isActive] && [window isKeyWindow], "the next window has no focus");
        say("hiding the last window");
        [window orderOut: nil];
        spin(1.5);
        checkStillActive("after the last window was hidden");

        // The other application can still be activated.
        // By this program first. A macOS that does not honour that for a program without a bundle (10.14.4) is then
        // asked to activate itself.
        [[NSRunningApplication runningApplicationWithProcessIdentifier: [other processIdentifier]]
                activateWithOptions: NSApplicationActivateIgnoringOtherApps];
        for (int i = 0; i < 20 && [NSApp isActive]; i++)
            spin(0.1);
        if ([NSApp isActive])
            [[commands fileHandleForWriting] writeData: [NSData dataWithBytes: "a" length: 1]];
        for (int i = 0; i < 20 && [NSApp isActive]; i++)
            spin(0.1);
        if ([NSApp isActive]) {
            // A Wayland compositor lets no program take the focus: the script that runs the test switches to the other
            // window as the user would, when it reads this line.
            printf("activate the other application now\n");
            for (int i = 0; i < 100 && [NSApp isActive]; i++)
                spin(0.1);
        }
        say("after the other application was activated");
        CHECK(![NSApp isActive], "still active although the other application was activated");

        [other terminate];
        [other waitUntilExit];
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
