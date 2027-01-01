// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// The in-window menu strip in the application's main window only (DarlingMenuBarStyle main, also what the default
// "auto" uses when the strips are used). The main window is NSApp's mainWindow (Apple's Window Programming Guide, "Key
// and Main Windows"):
//   1. two titled windows and a panel: only the main window carries the strip, the panel never does;
//   2. making the other window key and main moves the strip to it;
//   3. the window that gets or loses the strip grows or shrinks at its top: the content keeps its size, and where the
//      window system lets a program place its windows (X11), its place on the screen;
//   4. the key equivalent of a menu item works with the panel (no strip) as the key window;
//   5. closing the main window moves the strip to the window that was main before it.
// With the argument "each" (the harness sets DarlingMenuBarStyle to window) both titled windows carry the strip, as
// before the main-window style existed.
// Needs a window system (X11 or Wayland). Prints one PASS or FAIL line per check, "STAGE n" lines where a harness may take
// a screenshot, and exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

@interface NSWindow (MenuStripMainTest)
- (BOOL) hasMainMenu;
@end

@interface Target : NSObject {
@public
    int count;
}
@end

@implementation Target
- (void) newDocument: (id) sender {
    count++;
}
- (BOOL) validateMenuItem: (NSMenuItem *) item {
    return YES;
}
@end

static int failures;
static BOOL each;
static BOOL placed;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

// Runs the application's event loop for a while: the events are taken and dispatched as -[NSApplication run] does
static void runFor(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];

    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [NSApp updateWindows];
    }
}

static NSRect contentOf(NSWindow *window) {
    return [window contentRectForFrameRect: [window frame]];
}

// The content keeps its size, and its place where the window system puts windows where they are asked to be
static BOOL contentKept(NSWindow *window, NSRect before) {
    NSRect now = contentOf(window);

    return NSEqualSizes(now.size, before.size) && (!placed || NSEqualPoints(now.origin, before.origin));
}

// The frame is the content and the strip, at the content's top
static BOOL stripInFrame(NSWindow *window) {
    NSRect frame = [window frame], content = contentOf(window);

    return [window hasMainMenu] && NSHeight(frame) - NSHeight(content) >= 22 && NSMaxY(frame) - NSMaxY(content) >= 22;
}

static void stage(const char *name, NSWindow *first, NSWindow *second, NSPanel *panel) {
    printf("STAGE %s first=%d second=%d panel=%d main=%s\n", name, [first hasMainMenu], [second hasMainMenu],
           [panel hasMainMenu], [NSApp mainWindow] == first ? "first" : [NSApp mainWindow] == second ? "second" : "other");
}

// Command-N through the window system, to the window that has the keyboard focus
static void commandKey(CGKeyCode code, BOOL down) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, code, down);

    CGEventSetFlags(event, kCGEventFlagMaskCommand);
    CGEventPost(kCGSessionEventTap, event);
    CFRelease(event);
}

static void onAlarm(int sig) {
    printf("FAIL: timed out\n");
    _exit(1);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (!getenv("DISPLAY") && !getenv("WAYLAND_DISPLAY")) {
        printf("SKIP: no window system\n");
        return 0;
    }
    each = argc > 1 && strcmp(argv[1], "each") == 0;
    signal(SIGALRM, onAlarm);
    alarm(90);

    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        Target *target = [[Target alloc] init];
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        NSMenuItem *top = [menu addItemWithTitle: @"File" action: NULL keyEquivalent: @""];
        NSMenu *file = [[NSMenu alloc] initWithTitle: @"File"];
        NSMenuItem *newItem = [file addItemWithTitle: @"New" action: @selector(newDocument:) keyEquivalent: @"n"];

        [newItem setTarget: target];
        [top setSubmenu: file];
        [menu addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""];
        [NSApp setMainMenu: menu];
        [NSApp finishLaunching];
        [NSApp activateIgnoringOtherApps: YES];
        runFor(1);

        NSUInteger titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable;
        NSRect firstAsked = NSMakeRect(100, 300, 400, 250), secondAsked = NSMakeRect(620, 300, 400, 250);
        NSWindow *first = [[NSWindow alloc] initWithContentRect: firstAsked styleMask: titled
                                                        backing: NSBackingStoreBuffered defer: NO];
        NSWindow *second = [[NSWindow alloc] initWithContentRect: secondAsked styleMask: titled
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSPanel *panel = [[NSPanel alloc] initWithContentRect: NSMakeRect(100, 650, 250, 120)
                                                    styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow
                                                      backing: NSBackingStoreBuffered defer: NO];

        [first setReleasedWhenClosed: NO];
        [first setTitle: @"first"];
        [second setTitle: @"second"];
        [panel setTitle: @"panel"];
        expect([first hasMainMenu] == each, @"a window that is not main yet has the strip only with the window style");

        [first makeKeyAndOrderFront: nil];
        runFor(1);
        [second makeKeyAndOrderFront: nil];
        runFor(1);
        [panel orderFront: nil];
        runFor(1.5);
        stage("1", first, second, panel);
        NSRect firstContent = contentOf(first), secondContent = contentOf(second);
        placed = NSEqualPoints(firstContent.origin, firstAsked.origin) && NSEqualPoints(secondContent.origin, secondAsked.origin);
        printf("placed=%d\n", placed);
        expect([NSApp mainWindow] == second, @"the second window is the main window");
        expect(stripInFrame(second), @"the main window carries the strip, at the top of its frame");
        expect([first hasMainMenu] == each, each ? @"with the window style the other window carries one too"
                                                  : @"the other window has no strip");
        expect(![panel hasMainMenu], @"the panel has no strip");
        expect(NSEqualSizes(firstContent.size, firstAsked.size) && NSEqualSizes(secondContent.size, secondAsked.size),
               @"the content keeps the size it was made with");

        [first makeKeyAndOrderFront: nil];
        runFor(1.5);
        stage("2", first, second, panel);
        expect([NSApp mainWindow] == first, @"the first window is the main window now");
        expect(stripInFrame(first), @"the strip went over to the new main window");
        expect([second hasMainMenu] == each, each ? @"with the window style the second window keeps its strip"
                                                   : @"the window that is no longer main gave its strip up");
        expect(contentKept(first, firstContent), @"the window that got the strip kept its content");
        expect(contentKept(second, secondContent), @"the window that lost the strip kept its content");

        // The key equivalent of an item with the panel as the key window
        [panel makeKeyAndOrderFront: nil];
        runFor(1);
        expect([NSApp keyWindow] == panel && [NSApp mainWindow] == first, @"the panel is key, the first window main");
        expect([first hasMainMenu] && ![panel hasMainMenu], @"the strip stays on the main window while the panel is key");
        commandKey(0x2D, YES);
        commandKey(0x2D, NO);
        runFor(1);
        expect(target->count == 1, @"the key equivalent works with the panel as the key window");

        stage("3", first, second, panel);
        [first close];
        runFor(0.2);
        expect([second hasMainMenu], @"the main window closed: the strip moves to the window that was main before it");
        runFor(1.5);
        stage("4", first, second, panel);
        expect([second hasMainMenu] && ![panel hasMainMenu], @"the strip stays on that window");
        expect(contentKept(second, secondContent), @"its content stays where it was");
    }
    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS appkit-window-menu-strip-main%s\n", each ? " (each window)" : "");
    return 0;
}
