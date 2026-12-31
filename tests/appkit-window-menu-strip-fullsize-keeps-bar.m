// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Licensed under the MIT license, the same as the rest of this project.
//
// When the backend can show the screen menu bar and DarlingMenuBarStyle uses the main-window strip
// (default "auto" or "main"), a visible titled non-panel window with NSWindowStyleMaskFullSizeContentView
// keeps the menu bar on the screen rather than letting a secondary titled window (such as Settings)
// take an in-window strip and hide the screen menu bar.
// Prints PASS/FAIL lines and exits non-zero on failure.
#import <AppKit/AppKit.h>
#import "test-menu-bar-placement.h"
#include <objc/message.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;

static void expect(BOOL ok, NSString *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

@interface NSWindow (MainMenuQuery)
- (BOOL) hasMainMenu;
@end

@interface NSObject (CurrentDisplay)
+ (id) currentDisplay;
@end

@interface NonMainFullSizeWindow : NSWindow
@end

@implementation NonMainFullSizeWindow
- (BOOL) canBecomeMainWindow {
    return NO;
}
@end

static void spin(NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: until
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [NSApp updateWindows];
    }
}

static NSWindow *findBar(void) {
    id display = [NSClassFromString(@"NSDisplay") currentDisplay];
    id appMenu = [display valueForKey: @"_appMenu"];
    id controller = [appMenu valueForKey: @"_bar"];
    return [controller valueForKey: @"_bar"];
}

static BOOL barShown(void) {
    NSWindow *bar = findBar();
    return bar != nil && [bar isVisible];
}

static NSView *findView(NSView *view, NSString *className) {
    if ([NSStringFromClass([view class]) isEqualToString: className])
        return view;
    for (NSView *sub in [view subviews]) {
        NSView *found = findView(sub, className);
        if (found != nil)
            return found;
    }
    return nil;
}

static BOOL stripShown(NSWindow *window) {
    NSView *strip = findView([[window contentView] superview], @"NSMainMenuView");
    return strip != nil && ![strip isHidden];
}

static void onAlarm(int sig) {
    (void) sig;
    printf("FAIL: timed out\n");
    _exit(1);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    if (!getenv("DISPLAY") && !getenv("WAYLAND_DISPLAY")) {
        printf("SKIP: no window system\n");
        return 0;
    }
    signal(SIGALRM, onAlarm);
    alarm(60);

    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

        NSMenu *menu = [[NSMenu alloc] initWithTitle: @"Main"];
        NSMenuItem *fileItem = [menu addItemWithTitle: @"File" action: NULL keyEquivalent: @""];
        NSMenu *fileMenu = [[NSMenu alloc] initWithTitle: @"File"];
        [fileMenu addItemWithTitle: @"New" action: NULL keyEquivalent: @""];
        [fileItem setSubmenu: fileMenu];
        [menu addItemWithTitle: @"Edit" action: NULL keyEquivalent: @""];
        [NSApp setMainMenu: menu];
        [NSApp finishLaunching];
        [NSApp activateIgnoringOtherApps: YES];
        spin(0.5);

        SEL mainOnlySel = NSSelectorFromString(@"_menuStripOnMainWindowOnly");
        SEL onlyMenuSel = NSSelectorFromString(@"_menuStripIsOnlyMenu");
        BOOL mainOnly = [NSWindow respondsToSelector: mainOnlySel] &&
                        ((BOOL(*)(id, SEL)) objc_msgSend)([NSWindow class], mainOnlySel);
        BOOL onlyMenu = [NSWindow respondsToSelector: onlyMenuSel] &&
                        ((BOOL(*)(id, SEL)) objc_msgSend)([NSWindow class], onlyMenuSel);

        if (!mainOnly || onlyMenu || TestPlacesNoMenuBar()) {
            printf("SKIP: requires main-window strip style with screen menu bar support\n");
            return 0;
        }

        NSUInteger titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
        NSUInteger fullSizeMask = titled | NSWindowStyleMaskMiniaturizable |
                                  NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView;

        NSWindow *fullSize = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 80, 500, 340)
                                                         styleMask: fullSizeMask
                                                           backing: NSBackingStoreBuffered
                                                             defer: NO];
        [fullSize setReleasedWhenClosed: NO];
        [fullSize setTitle: @"Main"];

        NSRect settingsContent = NSMakeRect(220, 120, 360, 260);
        NSWindow *settings = [[NSWindow alloc] initWithContentRect: settingsContent
                                                         styleMask: titled
                                                           backing: NSBackingStoreBuffered
                                                             defer: NO];
        [settings setReleasedWhenClosed: NO];
        [settings setTitle: @"Settings"];
        NSRect initialSettingsFrame = [settings frame];

        // 1. Full-size main window shows the screen menu bar and carries no strip.
        [fullSize makeKeyAndOrderFront: nil];
        spin(0.8);
        expect(![fullSize hasMainMenu] && !stripShown(fullSize),
               @"full-size window carries no in-window strip");
        expect(barShown(), @"full-size window shows the screen menu bar");

        // 2. Opening a secondary titled window (Settings) keeps the screen menu bar.
        [settings makeKeyAndOrderFront: nil];
        spin(0.8);
        expect([NSApp mainWindow] == settings, @"Settings became the main window");
        expect(![settings hasMainMenu] && !stripShown(settings),
               @"Settings carries no in-window strip while a full-size window is visible");
        expect(NSEqualSizes([settings frame].size, initialSettingsFrame.size),
               @"Settings frame did not grow for a menu strip");
        expect(barShown(), @"screen menu bar stays visible when Settings opens");

        // 3. Focusing back to the full-size window keeps the screen menu bar.
        [fullSize makeKeyAndOrderFront: nil];
        spin(0.5);
        expect(![settings hasMainMenu] && ![fullSize hasMainMenu],
               @"no window carries a strip after returning to the full-size window");
        expect(barShown(), @"screen menu bar stays visible after returning to the full-size window");

        // 4. Closing the full-size window lets the sole remaining titled window carry the strip.
        [fullSize orderOut: nil];
        spin(0.8);
        expect([settings hasMainMenu] && stripShown(settings),
               @"Settings takes the strip once the full-size window is ordered out");
        expect(NSHeight([settings frame]) > NSHeight(initialSettingsFrame),
               @"Settings frame grew to carry the strip");
        expect(!barShown(), @"screen menu bar hides when Settings carries the strip");

        // 5. Re-ordering the full-size window on screen (even via orderFront:) removes the strip from Settings.
        [fullSize orderFront: nil];
        spin(0.8);
        expect(![settings hasMainMenu] && !stripShown(settings),
               @"re-showing full-size window removes the strip from Settings");
        expect(NSEqualSizes([settings frame].size, initialSettingsFrame.size),
               @"Settings frame shrank back to its no-strip size");
        expect(barShown(), @"screen menu bar returns when full-size window is shown again");

        // 6. Negative control: a full-size NSPanel does not suppress the strip on a regular titled window.
        [fullSize close];
        spin(0.5);
        [settings makeKeyAndOrderFront: nil];
        spin(0.5);
        NSPanel *fullSizePanel = [[NSPanel alloc] initWithContentRect: NSMakeRect(60, 60, 260, 140)
                                                            styleMask: titled | NSWindowStyleMaskUtilityWindow |
                                                                       NSWindowStyleMaskFullSizeContentView
                                                              backing: NSBackingStoreBuffered
                                                                defer: NO];
        [fullSizePanel setReleasedWhenClosed: NO];
        [fullSizePanel orderFront: nil];
        spin(0.5);
        expect([settings hasMainMenu] && stripShown(settings),
               @"a full-size NSPanel does not suppress the strip on a regular main window");
        expect(!barShown(), @"screen menu bar stays hidden when only a full-size NSPanel is open");

        // 7. Negative control: a non-panel NSWindow that cannot become main does not suppress the strip.
        NonMainFullSizeWindow *overlay = [[NonMainFullSizeWindow alloc] initWithContentRect: NSMakeRect(80, 80, 260, 140)
                                                                                  styleMask: fullSizeMask
                                                                                    backing: NSBackingStoreBuffered
                                                                                      defer: NO];
        [overlay setReleasedWhenClosed: NO];
        [overlay orderFront: nil];
        spin(0.5);
        expect([settings hasMainMenu] && stripShown(settings),
               @"a non-main full-size NSWindow subclass does not suppress the strip");
        expect(!barShown(), @"screen menu bar stays hidden when only a non-main full-size overlay is open");
        [overlay close];
        [overlay release];

        // 8. Negative control: with an empty application main menu, a full-size window does not suppress
        // a per-window menu strip on Settings (there is no screen menu bar to show).
        NSMenu *emptyMain = [[NSMenu alloc] initWithTitle: @"Empty"];
        NSMenu *perWindowMenu = [[NSMenu alloc] initWithTitle: @"Local"];
        [perWindowMenu addItemWithTitle: @"Window" action: NULL keyEquivalent: @""];
        [NSApp setMainMenu: emptyMain];
        [settings setMenu: perWindowMenu];
        [fullSize orderFront: nil];
        spin(0.8);
        expect([settings hasMainMenu] && stripShown(settings),
               @"empty mainMenu does not let a full-size window suppress Settings' per-window strip");
        [fullSize close];
        [NSApp setMainMenu: menu];
        [emptyMain release];
        [perWindowMenu release];

        [fullSizePanel close];
        [settings close];
        [fullSizePanel release];
        [settings release];
        [fullSize release];
        [fileMenu release];
        [menu release];
    }

    if (failures) {
        printf("FAIL: %d checks failed\n", failures);
        return 1;
    }
    printf("PASS appkit-window-menu-strip-fullsize-keeps-bar\n");
    return 0;
}
