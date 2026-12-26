/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// A window controller without a nib has its window loaded from the start:
// -isWindowLoaded is YES before any -window call, whether it was made with
// -init, -initWithWindow:nil or -initWithWindow: a window, and -window,
// -showWindow: and NSDocument -addWindowController: run none of
// -windowWillLoad, -loadWindow and -windowDidLoad. A controller with a nib name
// is not loaded until -window, which runs the three hooks in that order.
// Results as on macOS 26.1.
// Needs a display. Prints PASS/FAIL lines; exit status 1 on failure. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
static char hooks[256];

static void expect(BOOL ok, const char *label) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", label);
    failures += !ok;
}

static void record(const char *hook) {
    if (hooks[0] != '\0')
        strlcat(hooks, ",", sizeof hooks);
    strlcat(hooks, hook, sizeof hooks);
}

static NSWindow *newWindow(void) {
    return [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100)
                                       styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
}

// Records each loading hook; -loadWindow makes a window in code, so a nib name
// that names no nib still loads a window.
@interface HookController : NSWindowController
@end

@implementation HookController
- (void) windowWillLoad {
    record("windowWillLoad");
    [super windowWillLoad];
}

- (void) loadWindow {
    record("loadWindow");
    [self setWindow: [newWindow() autorelease]];
}

- (void) windowDidLoad {
    record("windowDidLoad");
    [super windowDidLoad];
}
@end

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];

        hooks[0] = '\0';
        HookController *plain = [[HookController alloc] init];
        expect([plain isWindowLoaded], "-init: the window is loaded before -window");
        expect([plain window] == nil && [plain window] == nil, "-init: -window returns nil twice");
        expect([plain isWindowLoaded], "-init: the window is still loaded after -window");
        [plain showWindow: nil];
        expect([plain isWindowLoaded] && [plain window] == nil, "-init: -showWindow: loads nothing");
        NSDocument *document = [[NSDocument alloc] init];
        [document addWindowController: plain];
        expect([plain isWindowLoaded], "-init: still loaded after -addWindowController:");
        expect([plain window] == nil, "-init: -window in a document returns nil");
        expect(hooks[0] == '\0', "-init: no loading hook runs");
        [document removeWindowController: plain];
        [document release];
        [plain release];

        hooks[0] = '\0';
        HookController *nilWindow = [[HookController alloc] initWithWindow: nil];
        expect([nilWindow isWindowLoaded], "-initWithWindow:nil: the window is loaded before -window");
        expect([nilWindow window] == nil, "-initWithWindow:nil: -window returns nil");
        expect([nilWindow isWindowLoaded] && hooks[0] == '\0', "-initWithWindow:nil: still loaded, no hook runs");
        [nilWindow release];

        hooks[0] = '\0';
        NSWindow *window = newWindow();
        HookController *given = [[HookController alloc] initWithWindow: window];
        expect([given isWindowLoaded], "-initWithWindow:w: the window is loaded before -window");
        expect([given window] == window, "-initWithWindow:w: -window returns w");
        expect([given isWindowLoaded] && hooks[0] == '\0', "-initWithWindow:w: still loaded, no hook runs");
        [given release];
        [window release];

        hooks[0] = '\0';
        HookController *nib = [[HookController alloc] initWithWindowNibName: @"NoSuchNib"];
        expect(![nib isWindowLoaded], "nib name: the window is not loaded before -window");
        expect([nib window] != nil, "nib name: -window returns the window -loadWindow made");
        printf("nib name hooks: %s\n", hooks);
        expect(strcmp(hooks, "windowWillLoad,loadWindow,windowDidLoad") == 0,
               "nib name: -window runs windowWillLoad, loadWindow, windowDidLoad in order");
        expect([nib isWindowLoaded], "nib name: the window is loaded after -window");
        [nib release];
    }
    printf("failures=%d\n", failures);
    return failures ? 1 : 0;
}
