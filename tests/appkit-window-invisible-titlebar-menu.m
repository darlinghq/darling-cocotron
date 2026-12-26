/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Contract: the application's main menu is always reachable. It is in the strip of a window that has a title
// bar, in the application's own menu bar window when no visible window carries a strip, and in the desktop's
// global menu where there is one. A titled window whose title bar is invisible (transparent, title and buttons
// hidden) has its content under the title bar area, so its frame is its content and it carries no strip.
//   - an application whose only window has an invisible title bar, shown like that from the first show, has its
//     menu bar window, and a menu opens from it;
//   - the window with a visible title bar again carries the strip (the frame grows by the strip's height and
//     keeps its origin and content size) and the menu bar window goes away; and back;
//   - setStyleMask: in both directions keeps the frame's origin, the content size and the frame/content
//     relation (-frameRectForContentRect:) consistent.
// Usage: appkit-window-invisible-titlebar-menu x11|wayland [registrar] (the backend in use is checked, SKIP on a
// mismatch). With the word registrar a global menu registrar owns its name on the session bus (see
// appkit-window-invisible-titlebar-menu-registrar.sh): the desktop shows the menu, so no bar is shown and no window
// carries a strip, and the frames are the contents in every state.
// Prints PASS lines, FAIL lines and a final PASS or FAIL.
#import <AppKit/AppKit.h>
#import "test-argument-words.h"
#import "test-menu-bar-placement.h"
#include <objc/message.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c, ...) do { if (c) { printf("PASS: "); printf(__VA_ARGS__); printf("\n"); } else { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface NSWindow (BackendCallbacks)
- (void) platformWindowActivated: (id) window displayIfNeeded: (BOOL) displayIfNeeded;
@end
@interface NSWindow (MainMenuQuery)
- (BOOL) hasMainMenu;
@end
@interface NSObject (CurrentDisplay)
+ (id) currentDisplay;
@end

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static int opened;

@interface Target : NSObject <NSMenuDelegate>
@end
@implementation Target
- (void) menuWillOpen: (NSMenu *) menu {
    opened++;
}
@end

static NSWindow *findBar(void) {
    id display = [NSClassFromString(@"NSDisplay") currentDisplay];
    id controller = [[display valueForKey: @"_appMenu"] valueForKey: @"_bar"];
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

static BOOL stripsUsed(void) {
    return ((BOOL(*)(id, SEL)) objc_msgSend)([NSWindow class], NSSelectorFromString(@"_usesInWindowMenuBar"));
}

static NSWindow *makeWindow(NSUInteger style, BOOL invisibleTitleBar) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 300, 200)
                                              styleMask: style
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
    [w setReleasedWhenClosed: NO];
    if (invisibleTitleBar) {
        [w setTitlebarAppearsTransparent: YES];
        [w setTitleVisibility: NSWindowTitleHidden];
        for (NSWindowButton b = NSWindowCloseButton; b <= NSWindowZoomButton; b++)
            [[w standardWindowButton: b] setHidden: YES];
    }
    return w;
}

// The frame keeps its origin, the content keeps its size and the frame is what the window computes for that
// content.
static void checkFrame(NSWindow *w, const char *what, CGFloat expectedHeightOverContent) {
    NSRect frame = [w frame];
    NSRect content = [w contentRectForFrameRect: frame];
    CHECK(frame.origin.x == 100 && frame.origin.y == 300, "%s: the frame origin is %g,%g", what, frame.origin.x, frame.origin.y);
    CHECK(content.size.width == 300 && content.size.height == 200, "%s: the content is %gx%g", what, content.size.width, content.size.height);
    CHECK(NSEqualRects([w frameRectForContentRect: content], frame), "%s: frameRectForContentRect: gives the frame", what);
    CHECK(frame.size.height - content.size.height == expectedHeightOverContent, "%s: the frame is %g over the content, expected %g", what, frame.size.height - content.size.height, expectedHeightOverContent);
    CHECK([[w contentView] frame].size.height == 200, "%s: the content view is %g high", what, [[w contentView] frame].size.height);
}

// Opens the first menu of the bar with a press and release on its title, as the user does, and closes it again.
static void openFromBar(void) {
    NSWindow *bar = findBar();
    NSView *view = findView([bar contentView], @"NSMainMenuView");
    if (view == nil) {
        CHECK(NO, "the menu bar window has a menu view");
        return;
    }
    NSRect rect = NSZeroRect;
    NSUInteger index = NSNotFound;
    for (CGFloat x = 0; x < [view bounds].size.width && index == NSNotFound; x++) {
        NSUInteger i = ((NSUInteger(*)(id, SEL, NSPoint, NSRect *)) objc_msgSend)(
                view, NSSelectorFromString(@"itemIndexAtPoint:rect:"), NSMakePoint(x, 4), &rect);
        if (i != NSNotFound)
            index = i;
    }
    if (index == NSNotFound) {
        CHECK(NO, "the menu bar has a title");
        return;
    }
    NSPoint at = [view convertPoint: NSMakePoint(NSMidX(rect), NSMidY(rect)) toView: nil];
    NSInteger number = [bar windowNumber];
    int before = opened;
    // The press starts the tracking loop, which runs here until the menu is closed: the release, an Escape key
    // and, as a last resort, a press outside end it from timers.
    NSTimer *release = [NSTimer timerWithTimeInterval: 0.3 repeats: NO block: ^(NSTimer *t) {
        [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: at modifierFlags: 0
                                            timestamp: [[NSProcessInfo processInfo] systemUptime]
                                         windowNumber: number context: nil eventNumber: 0 clickCount: 1 pressure: 0]
                 atStart: NO];
    }];
    NSTimer *escape = [NSTimer timerWithTimeInterval: 0.8 repeats: NO block: ^(NSTimer *t) {
        [NSApp postEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                          timestamp: [[NSProcessInfo processInfo] systemUptime]
                                       windowNumber: number context: nil characters: @"\033"
                        charactersIgnoringModifiers: @"\033" isARepeat: NO keyCode: 53]
                 atStart: NO];
    }];
    NSTimer *outside = [NSTimer timerWithTimeInterval: 1.5 repeats: NO block: ^(NSTimer *t) {
        [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(-50, -50) modifierFlags: 0
                                            timestamp: [[NSProcessInfo processInfo] systemUptime]
                                         windowNumber: number context: nil eventNumber: 0 clickCount: 1 pressure: 1]
                 atStart: NO];
    }];
    for (NSTimer *t in @[ release, escape, outside ])
        [[NSRunLoop currentRunLoop] addTimer: t forMode: NSRunLoopCommonModes];
    [NSApp sendEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: at modifierFlags: 0
                                        timestamp: [[NSProcessInfo processInfo] systemUptime]
                                     windowNumber: number context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
    for (NSTimer *t in @[ release, escape, outside ])
        [t invalidate];
    CHECK(opened > before, "a menu opened from the menu bar window");
}

int main(int argc, char **argv) {
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSString *backend = NSStringFromClass([[NSClassFromString(@"NSDisplay") currentDisplay] class]);
        const char *expected = argc > 1 ? argv[1] : "x11";
        if ([backend hasPrefix: @"Wayland"] != (strcmp(expected, "wayland") == 0)) {
            printf("SKIP: backend is %s, wanted %s\n", [backend UTF8String], expected);
            return 0;
        }

        Target *target = [Target new];
        NSMenu *main = [[NSMenu alloc] initWithTitle: @"Main"];
        for (NSString *name in @[ @"Test", @"Other" ]) {
            NSMenuItem *top = [main addItemWithTitle: name action: nil keyEquivalent: @""];
            NSMenu *sub = [[NSMenu alloc] initWithTitle: name];
            [sub setDelegate: target];
            [sub addItemWithTitle: @"Item" action: nil keyEquivalent: @""];
            [top setSubmenu: sub];
        }
        [NSApp setMainMenu: main];
        TestIgnoreArgumentWords();
        [NSApp finishLaunching];
        spin(0.5);

        BOOL registrar = argc > 2 && strcmp(argv[2], "registrar") == 0;
        if (registrar)
            spin(1.5);
        BOOL strips = stripsUsed();
        if (registrar && strips) {
            // The registrar is reached through the session bus on X11; a Wayland compositor shows the global menu
            // only through its own protocol (KWin), so there is none to test on the others.
            printf("SKIP: the desktop does not show the global menu here (strips are used)\n");
            return 0;
        }
        if (strips && TestPlacesNoMenuBar()) {
            // Every titled window keeps its strip then (appkit-window-menu-strip-fullsize.m).
            printf("SKIP: no menu bar window can be placed here\n");
            return 0;
        }
        if (registrar)
            CHECK(!strips, "with a registrar the windows carry no strip");
        // What the strip adds to a window's frame, measured on a window with a visible title bar (made the main window,
        // which has the strip also when only the main window has it).
        NSWindow *plain = makeWindow(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable, NO);
        [plain makeKeyAndOrderFront: nil];
        CGFloat visibleExtra = [plain frame].size.height - 200;
        [plain close];
        CGFloat strip = [[NSWindow class] frameRectForContentRect: NSMakeRect(0, 0, 300, 200)
                                                         styleMask: NSWindowStyleMaskTitled].size.height -
                        [[NSWindow class] frameRectForContentRect: NSMakeRect(0, 0, 300, 200)
                                                         styleMask: NSWindowStyleMaskBorderless].size.height;
        (void) strip;

        // 1. The first show of a window with an invisible title bar.
        NSWindow *w = makeWindow(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                         NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable, YES);
        [w orderFront: nil];
        [NSApp activateIgnoringOtherApps: YES];
        [w platformWindowActivated: nil displayIfNeeded: NO];
        spin(1.0);
        checkFrame(w, "first show", 0);
        CHECK(!stripShown(w), "first show: the window carries no strip");
        CHECK(![w hasMainMenu] || !strips, "first show: the window does not claim a menu");
        if (strips) {
            CHECK(barShown(), "first show: the menu bar window is shown");
            if (barShown())
                openFromBar();
            CHECK(!barShown() || [NSApp isActive], "first show: still alive after the menu closed");
        } else {
            CHECK(YES, "the menu is not in the windows here (global menu or screen menu): the strips are not used");
        }
        if (registrar)
            CHECK(!barShown(), "with a registrar no menu bar window is shown");

        // 2. The title bar becomes visible: the window takes the menu back into itself.
        [w setTitlebarAppearsTransparent: NO];
        spin(1.0);
        if (registrar)
            CHECK(!barShown(), "with a registrar no menu bar window is shown");
        checkFrame(w, "visible title bar", strips ? visibleExtra : 0);
        if (strips) {
            CHECK(stripShown(w), "visible title bar: the window carries the strip");
            CHECK(!barShown(), "visible title bar: the menu bar window is gone");
        }

        // 3. And invisible again.
        [w setTitlebarAppearsTransparent: YES];
        spin(1.0);
        checkFrame(w, "invisible again", 0);
        CHECK(!stripShown(w), "invisible again: no strip");
        if (strips)
            CHECK(barShown(), "invisible again: the menu bar window is back");

        // 4. setStyleMask: in both directions, from a visible title bar and from an invisible one.
        [w setTitlebarAppearsTransparent: NO];
        spin(0.5);
        checkFrame(w, "visible again", strips ? visibleExtra : 0);
        NSUInteger titled = [w styleMask];
        [w setStyleMask: titled | NSWindowStyleMaskFullSizeContentView];
        spin(0.5);
        NSRect fullsize = [w frame];
        CHECK(fullsize.origin.x == 100 && fullsize.origin.y == 300, "full-size content: the frame origin is kept");
        CHECK(NSEqualRects([w frameRectForContentRect: [w contentRectForFrameRect: fullsize]], fullsize),
              "full-size content: the frame and the content agree");
        [w setStyleMask: titled];
        spin(0.5);
        checkFrame(w, "back from full-size content", strips ? visibleExtra : 0);
        [w setTitlebarAppearsTransparent: YES];
        for (NSWindowButton b = NSWindowCloseButton; b <= NSWindowZoomButton; b++)
            [[w standardWindowButton: b] setHidden: YES];
        [w setStyleMask: titled & ~NSWindowStyleMaskMiniaturizable];
        spin(0.5);
        checkFrame(w, "invisible title bar, other style", 0);
        if (strips)
            CHECK(barShown(), "invisible title bar, other style: the menu bar window is shown");
        [w setStyleMask: titled];
        spin(0.5);
        checkFrame(w, "invisible title bar, style restored", 0);

        // 5. A second window with a visible title bar carries the strip, and the bar goes away.
        NSWindow *second = makeWindow(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable, NO);
        [second orderFront: nil];
        spin(1.0);
        if (strips) {
            CHECK(stripShown(second), "a window with a visible title bar carries the strip");
            CHECK(!barShown(), "the menu bar window is gone while a window carries the strip");
        }
        if (registrar)
            CHECK(!barShown(), "with a registrar no menu bar window is shown");
        [second close];
        spin(1.0);
        if (strips)
            CHECK(barShown(), "the menu bar window is back when that window closed");
        [w close];
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
