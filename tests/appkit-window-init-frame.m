// Copyright (C) 2026 Darling contributors
//
// Licensed under the MIT license, the same as the rest of this project.
//
// Contract: -[NSWindow initWithContentRect:styleMask:backing:defer:] takes the content area in screen coordinates, and the
// window is there, on whatever screen that is; -initWithContentRect:styleMask:backing:defer:screen: takes it relative to the
// origin of the given screen, or to (0, 0) with no screen
// (https://developer.apple.com/documentation/appkit/nswindow/init(contentrect:stylemask:backing:defer:screen:)).
// QUIRK: a titled window made with the first one is moved onto the main screen if nothing of it would lie in the visible
// frame of that screen. Where on the main screen is not checked: Darling does not follow macOS there.
//   appkit-window-init-frame [show]
// Without "show" no window is shown, and it passes on macOS 26.7.3 (two screens). "show" (Darling only, not checked on macOS)
// then opens a key window on the second screen, which makes that the main screen, and checks the given screens again. The
// parts about a second screen are skipped with one screen.
// Prints PASS, FAIL and SKIP lines and exits non-zero on a FAIL.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL ok, NSString *what, NSRect got) {
    printf("%s: %s (%s)\n", ok ? "PASS" : "FAIL", [what UTF8String], [NSStringFromRect(got) UTF8String]);
    if (!ok)
        failures++;
}

static NSRect designatedRect;

@interface RecordingWindow : NSWindow
@end
@implementation RecordingWindow
- (instancetype) initWithContentRect: (NSRect) rect
                           styleMask: (NSWindowStyleMask) style
                             backing: (NSBackingStoreType) backing
                               defer: (BOOL) defer
{
    designatedRect = rect;
    return [super initWithContentRect: rect styleMask: style backing: backing defer: defer];
}
@end

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL) canBecomeKeyWindow {
    return YES;
}
@end

static const NSWindowStyleMask borderless = NSWindowStyleMaskBorderless;
static const NSWindowStyleMask titled = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable;

static NSRect frameOf(NSRect content, NSWindowStyleMask style) {
    return [[[[NSWindow alloc] initWithContentRect: content styleMask: style backing: NSBackingStoreBuffered
                                             defer: YES] autorelease] frame];
}

static void checkAsAsked(NSString *what, NSRect content, NSWindowStyleMask style) {
    NSRect got = frameOf(content, style);
    expect(NSEqualRects(got, [NSWindow frameRectForContentRect: content styleMask: style]), what, got);
}

static void test_quirk_titled_window_moved_to_main_screen(NSString *what, NSRect content) {
    NSRect got = frameOf(content, titled);
    expect(NSIntersectsRect(got, [[NSScreen mainScreen] visibleFrame]),
           [@"titled, moved onto the main screen: " stringByAppendingString: what], got);
}

static void checkOnScreen(NSString *what, NSScreen *screen, NSWindowStyleMask style) {
    NSRect content = NSMakeRect(200, 300, 400, 200);
    NSPoint origin = [screen frame].origin;
    NSWindow *window = [[[RecordingWindow alloc] initWithContentRect: content styleMask: style
                                                             backing: NSBackingStoreBuffered defer: YES
                                                              screen: screen] autorelease];
    NSRect want = [NSWindow frameRectForContentRect: NSOffsetRect(content, origin.x, origin.y) styleMask: style];

    expect(NSEqualRects([window frame], want), [what stringByAppendingString: @", relative to the screen"], [window frame]);
    expect(NSEqualRects(designatedRect, content),
           [what stringByAppendingString: @", the designated initializer gets the same rectangle"], designatedRect);
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    BOOL show = argc > 1 && strcmp(argv[1], "show") == 0;
    [NSApp setActivationPolicy: show ? NSApplicationActivationPolicyRegular : NSApplicationActivationPolicyProhibited];

    NSScreen *mainScreen = [NSScreen mainScreen], *second = nil;
    for (NSScreen *screen in [NSScreen screens]) {
        if (screen != mainScreen)
            second = screen;
    }
    NSRect frame = [mainScreen frame];
    NSRect inside = NSMakeRect(NSMinX(frame) + 200, NSMinY(frame) + 300, 400, 200);
    NSRect pastLeft = NSMakeRect(NSMinX(frame) - 100, NSMinY(frame) + 300, 400, 200);
    NSRect outside[4] = {NSMakeRect(9000, 300, 400, 200), NSMakeRect(-9000, 300, 400, 200), NSMakeRect(200, 9000, 400, 200),
                         NSMakeRect(200, -9000, 400, 200)};
    NSString *sides[4] = {@"right of all screens", @"left of all screens", @"above all screens", @"below all screens"};

    checkAsAsked(@"borderless, on the main screen", inside, borderless);
    checkAsAsked(@"borderless, partly left of the main screen", pastLeft, borderless);
    checkAsAsked(@"titled, on the main screen", inside, titled);
    checkAsAsked(@"titled, partly left of the main screen", pastLeft, titled);
    for (int i = 0; i < 4; i++) {
        checkAsAsked([@"borderless, " stringByAppendingString: sides[i]], outside[i], borderless);
        test_quirk_titled_window_moved_to_main_screen(sides[i], outside[i]);
    }
    checkOnScreen(@"borderless, no screen", nil, borderless);
    checkOnScreen(@"titled, no screen", nil, titled);
    checkOnScreen(@"borderless, the main screen", mainScreen, borderless);
    checkOnScreen(@"titled, the main screen", mainScreen, titled);

    if (second == nil) {
        printf("SKIP: one screen, nothing checked on a second one\n");
    } else {
        NSPoint origin = [second frame].origin;
        NSRect there = NSMakeRect(origin.x + 200, origin.y + 300, 400, 200);
        checkAsAsked(@"borderless, on the second screen", there, borderless);
        test_quirk_titled_window_moved_to_main_screen(@"on the second screen", there);
        checkOnScreen(@"borderless, the second screen", second, borderless);
        checkOnScreen(@"titled, the second screen", second, titled);

        // A frame an application kept and sets on its new window.
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: inside styleMask: titled backing: NSBackingStoreBuffered
                                                            defer: YES] autorelease];
        [window setFrame: there display: NO];
        expect(NSEqualRects([window frame], there), @"titled, a frame on the second screen set before it is shown", [window frame]);

        if (show) {
            KeyWindow *key = [[[KeyWindow alloc] initWithContentRect: there styleMask: borderless
                                                             backing: NSBackingStoreBuffered defer: NO] autorelease];
            [key setReleasedWhenClosed: NO];
            [NSApp finishLaunching];
            [key makeKeyAndOrderFront: nil];
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 2]];
            expect([NSScreen mainScreen] == second, @"the key window is on the second screen", [key frame]);
            checkOnScreen(@"key window on the second screen: titled, the second screen", second, titled);
            checkOnScreen(@"key window on the second screen: titled, the first one", mainScreen, titled);
        }
    }
    printf("%d failure(s)\n", failures);
    [pool release];
    return failures != 0;
}
