// Copyright (C) 2026 Lubos Dolezel
//
// One state hides the menu bar, seen through HIToolbox (HideMenuBar, SetSystemUIMode), AppKit (presentation options,
// +[NSMenu setMenuBarVisible:]) and Quartz Display Services (CGDisplayCapture), with the menu inside the window and
// with the bar along the top of the screen. The correspondence of the calls was observed on macOS 10.14.4.
// Build: clang -framework AppKit -framework Carbon appkit-carbon-menu-bar-visibility.m (no ARC)
// With the argument "screen" the menu is asked to be outside the windows; without one both cases are run.
#import <AppKit/AppKit.h>
#include <Carbon/Carbon.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>

extern char **environ;

static int failures;
static const char *style = "auto";
#define CHECK(c, what) do { if (!(c)) { fprintf(stderr, "FAIL line %d (%s, %s): %s\n", __LINE__, style, what, #c); failures++; } } while (0)

static NSWindow *window;

static void pump(double seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([until timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

// The menu bar along the top of the screen: a window of this process along the whole top edge. (Its level is not
// looked at: not every window system reports it.)
static BOOL barOnScreen(void) {
    NSArray *list = (NSArray *) CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
    CGRect display = CGDisplayBounds(CGMainDisplayID());
    BOOL found = NO;
    for (NSDictionary *info in list) {
        CGRect bounds = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((CFDictionaryRef) [info objectForKey: (id) kCGWindowBounds], &bounds);
        if ([[info objectForKey: (id) kCGWindowOwnerPID] intValue] == getpid() &&
            CGRectGetMinY(bounds) == CGRectGetMinY(display) && CGRectGetWidth(bounds) == CGRectGetWidth(display) &&
            CGRectGetHeight(bounds) < 50)
            found = YES;
    }
    [list release];
    return found;
}

// What the window's frame has around its content: the title bar and, when it carries it, the menu
static CGFloat aroundContent(void) {
    return NSHeight([window frame]) - NSHeight([[window contentView] frame]);
}

static CGFloat bareHeight;

static BOOL menuInWindow(void) {
    return aroundContent() > bareHeight + 1;
}

static void expectShown(const char *what) {
    for (int i = 0; i < 30 && !menuInWindow() && !barOnScreen(); i++)
        pump(0.1);
    CHECK(menuInWindow() != barOnScreen(), what);
    CHECK(IsMenuBarVisible(), what);
    CHECK(GetMBarHeight() > 0, what);
    CHECK([NSMenu menuBarVisible], what);
    CHECK(NSHeight([[window contentView] frame]) == 200, what);
}

static void expectNoMenu(const char *what) {
    for (int i = 0; i < 30 && (menuInWindow() || barOnScreen()); i++)
        pump(0.1);
    CHECK(!menuInWindow(), what);
    CHECK(!barOnScreen(), what);
    CHECK(NSHeight([[window contentView] frame]) == 200, what);
}

static void expectHidden(const char *what) {
    expectNoMenu(what);
    CHECK(!IsMenuBarVisible(), what);
    CHECK(GetMBarHeight() == 0, what);
    CHECK(![NSMenu menuBarVisible], what);
}

static void expectMode(SystemUIMode mode, SystemUIOptions options, NSUInteger presentation, const char *what) {
    SystemUIOptions gotOptions = 0;
    SystemUIMode gotMode = GetSystemUIMode(&gotOptions);
    CHECK(gotMode == mode, what);
    CHECK(gotOptions == options, what);
    CHECK([NSApp presentationOptions] == presentation, what);
}

// The calls seen from each other, as observed on macOS 10.14.4
static void checkState(void) {
    static const struct { SystemUIMode mode; SystemUIOptions options; NSUInteger presentation; } set[] = {
        {0, 0, 0}, {1, 0, 1}, {2, 0, 2}, {3, 0, 10}, {4, 0, 5},
        {0, 1, 4}, {2, 1, 6}, {3, 1, 6}, {4, 1, 5},
        {0, 4, 16}, {0, 8, 0}, {0, 64, 256}, {2, 8, 34}, {3, 16, 74}, {4, 32, 133}, {3, 64, 266},
    };
    for (size_t i = 0; i < sizeof(set) / sizeof(set[0]); i++) {
        char what[64];
        snprintf(what, sizeof(what), "SetSystemUIMode(%d, %d)", (int) set[i].mode, (int) set[i].options);
        CHECK(SetSystemUIMode(set[i].mode, set[i].options) == noErr, what);
        expectMode(set[i].mode, set[i].options, set[i].presentation, what);
        CHECK(!IsMenuBarVisible() == ((set[i].presentation & 12) != 0), what);
        CHECK([NSMenu menuBarVisible] == IsMenuBarVisible(), what);
    }
    CHECK(SetSystemUIMode(5, 0) == paramErr, "SetSystemUIMode(5)");

    static const struct { NSUInteger presentation; SystemUIMode mode; SystemUIOptions options; } got[] = {
        {0, 0, 0}, {1, 1, 0}, {2, 2, 0}, {4, 0, 1}, {5, 4, 0}, {6, 3, 1}, {10, 3, 0},
        {21, 4, 4}, {42, 3, 8}, {266, 3, 64},
    };
    SetSystemUIMode(kUIModeNormal, 0);
    for (size_t i = 0; i < sizeof(got) / sizeof(got[0]); i++) {
        char what[64];
        snprintf(what, sizeof(what), "setPresentationOptions: %lu", (unsigned long) got[i].presentation);
        @try {
            [NSApp setPresentationOptions: got[i].presentation];
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: %s raised %s\n", what, [[e reason] UTF8String]);
            failures++;
        }
        expectMode(got[i].mode, got[i].options, got[i].presentation, what);
    }
    HideMenuBar();
    expectMode(kUIModeAllHidden, 0, 10, "HideMenuBar");
    ShowMenuBar();
    expectMode(kUIModeNormal, 0, 0, "ShowMenuBar");
}

static void checkScreen(void) {
    // Ground truth for the window without a menu in it
    HideMenuBar();
    pump(0.5);
    bareHeight = aroundContent();
    ShowMenuBar();
    pump(0.5);
    expectShown("at start");

    HideMenuBar();
    expectHidden("HideMenuBar");
    [NSMenu setMenuBarVisible: YES];
    expectShown("setMenuBarVisible:YES after HideMenuBar");

    [NSMenu setMenuBarVisible: NO];
    expectHidden("setMenuBarVisible:NO");
    ShowMenuBar();
    expectShown("ShowMenuBar after setMenuBarVisible:NO");

    SetSystemUIMode(kUIModeAllSuppressed, 0);
    expectHidden("SetSystemUIMode(kUIModeAllSuppressed)");
    [NSApp setPresentationOptions: NSApplicationPresentationDefault];
    expectShown("default options after SetSystemUIMode");

    [NSApp setPresentationOptions: NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar];
    expectHidden("presentation options");
    SetSystemUIMode(kUIModeNormal, 0);
    expectShown("SetSystemUIMode(kUIModeNormal) after the options");

    // A captured display shows only what the application draws; the calls about the menu bar do not change
    CHECK(CGDisplayCapture(CGMainDisplayID()) == kCGErrorSuccess, "CGDisplayCapture");
    expectNoMenu("CGDisplayCapture");
    CHECK(IsMenuBarVisible(), "CGDisplayCapture");
    CHECK(CGDisplayRelease(CGMainDisplayID()) == kCGErrorSuccess, "CGDisplayRelease");
    expectShown("CGDisplayRelease");
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc > 1) {
        style = argv[1];
        CFPreferencesSetAppValue(CFSTR("DarlingMenuBarStyle"), CFSTR("screen"), kCFPreferencesCurrentApplication);
    }
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

    NSMenu *menu = [[NSMenu new] autorelease];
    NSMenu *file = [[[NSMenu alloc] initWithTitle: @"File"] autorelease];
    [file addItemWithTitle: @"Close" action: @selector(performClose:) keyEquivalent: @"w"];
    [[menu addItemWithTitle: @"File" action: NULL keyEquivalent: @""] setSubmenu: file];
    [NSApp setMainMenu: menu];

    window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 320, 200)
                                         styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered
                                             defer: NO];
    [window makeKeyAndOrderFront: nil];
    [NSApp finishLaunching];
    [NSApp activateIgnoringOtherApps: YES];
    pump(1.0);

    if (argc == 1)
        checkState();
    checkScreen();

    if (argc == 1) {
        pid_t child = 0;
        char *childArgs[] = {argv[0], "screen", NULL};
        int status = 1;
        [window orderOut: nil];
        [NSApp setMainMenu: nil];
        pump(0.5);
        CHECK(posix_spawn(&child, argv[0], NULL, NULL, childArgs, environ) == 0, "spawn");
        CHECK(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0, "screen style");
    }
    [pool drain];
    if (failures == 0 && argc == 1)
        printf("PASS\n");
    return failures ? 1 : 0;
}
