// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Contract: the menu bar is on the first screen of +[NSScreen screens], wherever the key window is, and as wide as that
// screen. +[NSScreen mainScreen] is the screen of the key window and can be another one
// (https://developer.apple.com/documentation/appkit/nsscreen/screens). macOS has a bar on every screen while "Displays
// have separate Spaces" is on; Darling has one bar.
// Usage: appkit-menu-bar-first-screen [layout]. Needs two screens and no desktop global menu (SKIP otherwise), on X11 or on
// a Wayland compositor with wlr-layer-shell. With the word layout it prints READY, waits for the screens to change
// and checks the bar again; appkit-global-menu/run-kwin-two-outputs.py uses that.
// Prints PASS and FAIL lines and exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#include <stdio.h>

@interface NSObject (CurrentDisplay)
+ (id) currentDisplay;
@end

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL) canBecomeKeyWindow {
    return YES;
}
@end

static int failures;
static BOOL screensChanged;

@interface Observer : NSObject
@end
@implementation Observer
- (void) screensDidChange: (NSNotification *) notification {
    screensChanged = YES;
}
@end

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

// -windows does not list the bar; the display's menu object holds it.
static NSWindow *findBar(void) {
    id display = [NSClassFromString(@"NSDisplay") currentDisplay];
    return [[[display valueForKey: @"_appMenu"] valueForKey: @"_bar"] valueForKey: @"_bar"];
}

static void checkBar(NSString *when) {
    NSWindow *bar = findBar();
    NSRect screen = [[[NSScreen screens] objectAtIndex: 0] frame], frame = [bar frame];

    expect([bar isVisible], [when stringByAppendingString: @": the menu bar is shown"]);
    expect(NSMinX(frame) == NSMinX(screen) && NSMaxY(frame) == NSMaxY(screen) && NSWidth(frame) == NSWidth(screen),
           [NSString stringWithFormat: @"%@: it is along the top of the first screen (bar %@, screen %@)", when,
                                       NSStringFromRect(frame), NSStringFromRect(screen)]);
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSArray *screens = [NSScreen screens];
        if ([screens count] < 2) {
            printf("SKIP: needs two screens\n");
            return 0;
        }
        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        [menu addItemWithTitle: @"File" action: NULL keyEquivalent: @""];
        [NSApp setMainMenu: menu];
        [[NSNotificationCenter defaultCenter] addObserver: [Observer new]
                                                 selector: @selector(screensDidChange:)
                                                     name: NSApplicationDidChangeScreenParametersNotification
                                                   object: nil];
        TestIgnoreArgumentWords();
        [NSApp finishLaunching];

        // A borderless window has no strip for the menu, so the bar is shown.
        NSPoint first = [[screens objectAtIndex: 0] frame].origin, second = [[screens objectAtIndex: 1] frame].origin;
        NSWindow *window = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                        styleMask: NSWindowStyleMaskBorderless
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO];
        [window setFrameOrigin: NSMakePoint(second.x + 100, second.y + 100)];
        [window makeKeyAndOrderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        spin(2);
        if (findBar() == nil) {
            printf("SKIP: the menu is not in a menu bar window here\n");
            return 0;
        }
        expect([NSScreen mainScreen] == [[NSScreen screens] objectAtIndex: 1], @"the key window's screen is the main screen");
        checkBar(@"key window on the second screen");
        [window setFrameOrigin: NSMakePoint(first.x + 100, first.y + 100)];
        spin(1);
        checkBar(@"key window moved to the first screen");
        [window setFrameOrigin: NSMakePoint(second.x + 100, second.y + 100)];
        spin(1);
        checkBar(@"key window moved back");

        if (argc > 1 && strcmp(argv[1], "layout") == 0) {
            printf("READY\n");
            for (int i = 0; i < 60 && !screensChanged; i++)
                spin(0.5);
            expect(screensChanged, @"the screens changed");
            spin(1.5);
            checkBar(@"after the screens changed");
            printf("CHANGED\n");
            spin(10);
        }
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
