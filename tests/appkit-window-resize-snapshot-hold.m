// Copyright (C) 2026 Lubos Dolezel
//
// SPI that WKWebView sends to its window whenever the view is resized, so a WKWebView in a window needs it.
// Same results on macOS 26.7.3: a window responds to -_holdResizeSnapshotWithReason: and returns nil when it is not
// in a live resize, before it was shown and while it is shown; the window still resizes afterwards.
// Build: clang -framework AppKit appkit-window-resize-snapshot-hold.m
#import <AppKit/AppKit.h>
#include <objc/message.h>
#include <stdio.h>

static int fail;

#define CHECK(c) do { if (!(c)) { printf("FAIL: %s (line %d)\n", #c, __LINE__); fail = 1; } } while (0)

typedef void (^Handler)(void);

static Handler hold(NSWindow *window) {
    return ((Handler (*)(id, SEL, NSString *)) objc_msgSend)(window, sel_registerName("_holdResizeSnapshotWithReason:"),
                                                             @"test");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: YES];
        [window setReleasedWhenClosed: NO];
        CHECK([window respondsToSelector: sel_registerName("_holdResizeSnapshotWithReason:")]);
        @try {
            CHECK(hold(window) == nil);
            [window orderFront: nil];
            CHECK(hold(window) == nil);
            [window setContentSize: NSMakeSize(300, 200)];
            CHECK(NSEqualSizes([window frame].size, NSMakeSize(300, 200)));
        } @catch (NSException *e) {
            printf("FAIL: raised %s\n", [[e reason] UTF8String]);
            fail = 1;
        }
        [window close];
        [window release];
    }
    if (!fail)
        printf("PASS\n");
    return fail;
}
