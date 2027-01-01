// CFLAGS: -framework Foundation -framework AppKit
// SPDX-License-Identifier: MIT
// Copyright (C) 2026 Lubos Dolezel
//
// A save or open panel on a screen that is smaller than the panel's minimum size keeps that size, at which its parts have room. On a
// screen between the two sizes it is as large as the screen. The screen is one of the test's own: the display of the test may be larger.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static int failures;
static NSSize screenSize;

@interface SmallScreen : NSScreen
@end

@implementation SmallScreen
- (NSRect) frame {
    return NSMakeRect(0, 0, screenSize.width, screenSize.height);
}
- (NSRect) visibleFrame {
    return [self frame];
}
@end

static id smallScreen(id self, SEL _cmd) {
    static SmallScreen *screen;

    if (screen == nil)
        screen = [[SmallScreen alloc] init];
    return screen;
}

@interface Watcher : NSObject {
  @public
    NSSavePanel *panel;
    NSSize shown;
}
@end

@implementation Watcher
- (void) look: (NSTimer *) timer {
    shown = [panel frame].size;
    [NSApp abortModal];
}
@end

static void check(NSSavePanel *panel, const char *name, NSSize available) {
    Watcher *watcher = [Watcher new];
    NSSize least = [panel minSize];
    NSSize expected = NSMakeSize(MAX(available.width, least.width), MAX(available.height, least.height));

    screenSize = available;
    watcher->panel = panel;
    [panel setFrame: NSMakeRect(0, 0, 900, 800) display: NO];
    NSTimer *timer = [NSTimer timerWithTimeInterval: 0.3 target: watcher selector: @selector(look:) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
    [panel runModal];
    if (least.width < 200 || least.height < 100 || !NSEqualSizes(watcher->shown, expected)) {
        failures++;
        printf("FAIL: %s on a screen of %s is %s, with the minimum %s\n", name, [NSStringFromSize(available) UTF8String],
               [NSStringFromSize(watcher->shown) UTF8String], [NSStringFromSize(least) UTF8String]);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        class_replaceMethod([NSSavePanel class], @selector(screen), (IMP) smallScreen, "@@:");
        check([NSSavePanel savePanel], "NSSavePanel", NSMakeSize(320, 200));
        check([NSOpenPanel openPanel], "NSOpenPanel", NSMakeSize(320, 200));
        check([NSSavePanel savePanel], "NSSavePanel", NSMakeSize(700, 600));
        if (failures == 0)
            printf("PASS appkit-save-panel-small-screen\n");
    }
    return failures != 0;
}
