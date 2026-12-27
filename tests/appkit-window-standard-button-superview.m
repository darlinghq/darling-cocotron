// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: the standard window buttons of a titled window have a superview: the three share one title bar view, which is
// in the window's frame view, and a window that has none of them has none of the buttons. Observed on macOS 26.7.3
// (on macOS the title bar view is an NSTitlebarView in an NSTitlebarContainerView).
// Build: clang -fno-objc-arc -framework AppKit appkit-window-standard-button-superview.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                       styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                                  NSWindowStyleMaskResizable |
                                                                  NSWindowStyleMaskMiniaturizable
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        NSButton *close = [window standardWindowButton: NSWindowCloseButton];
        CHECK(close != nil);
        NSView *titlebar = [close superview];
        CHECK(titlebar != nil);
        CHECK([[window standardWindowButton: NSWindowMiniaturizeButton] superview] == titlebar);
        CHECK([[window standardWindowButton: NSWindowZoomButton] superview] == titlebar);
        CHECK([titlebar superview] != nil && [[titlebar superview] superview] == [[window contentView] superview]);
        CHECK([titlebar frame].size.width == 400);
        CHECK([titlebar isDescendantOf: [[window contentView] superview]]);

        // the buttons keep acting on the window and the content view is unaffected
        CHECK([close target] == window && [close action] == NSSelectorFromString(@"_close:"));
        CHECK(NSEqualRects([[window contentView] frame], NSMakeRect(0, 0, 400, 300)) ||
              [[window contentView] frame].size.width == 400);

        NSWindow *plain = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                      styleMask: NSWindowStyleMaskBorderless
                                                        backing: NSBackingStoreBuffered
                                                          defer: YES];
        CHECK([plain standardWindowButton: NSWindowCloseButton] == nil);
        [plain release];
        [window release];
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
