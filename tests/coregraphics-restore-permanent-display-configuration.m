/*
 * Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 */
// CGRestorePermanentDisplayConfiguration() (documented in <CoreGraphics/CGDirectDisplay.h>): puts the displays
// back to the configuration the user set, undoing the mode changes this process made. Without such a change
// it does nothing. The mode-restoring part needs a display with a second mode (the runner of
// coregraphics-display-mode-switch.sh prepares one); without it that part prints SKIP.
// Link with -framework AppKit -framework CoreGraphics.
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

extern void CGRestorePermanentDisplayConfiguration(void);

#define CHECK(n, cond) do { if (!(cond)) { printf("FAIL check %d: %s\n", n, #cond); return n; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGDirectDisplayID display = CGMainDisplayID();

        CGDisplayModeRef before = CGDisplayCopyDisplayMode(display);
        CHECK(1, before != NULL);
        size_t w = CGDisplayModeGetWidth(before), h = CGDisplayModeGetHeight(before);

        // Nothing was changed: the call is harmless, repeatedly.
        CGRestorePermanentDisplayConfiguration();
        CGRestorePermanentDisplayConfiguration();
        CGDisplayModeRef same = CGDisplayCopyDisplayMode(display);
        CHECK(2, CGDisplayModeGetWidth(same) == w && CGDisplayModeGetHeight(same) == h);
        CGDisplayModeRelease(same);

        CFArrayRef modes = CGDisplayCopyAllDisplayModes(display, NULL);
        CGDisplayModeRef other = NULL;
        for (CFIndex i = 0; modes != NULL && i < CFArrayGetCount(modes); i++) {
            CGDisplayModeRef m = (CGDisplayModeRef) CFArrayGetValueAtIndex(modes, i);
            if (CGDisplayModeGetWidth(m) != w || CGDisplayModeGetHeight(m) != h) {
                other = m;
                break;
            }
        }
        if (other == NULL) {
            printf("SKIP the display has no second mode\nPASS (no-change checks)\n");
            return 0;
        }
        if (CGDisplaySetDisplayMode(display, other, NULL) != kCGErrorSuccess) {
            printf("SKIP the backend cannot change the mode\nPASS (no-change checks)\n");
            return 0;
        }
        CGDisplayModeRef changed = CGDisplayCopyDisplayMode(display);
        CHECK(3, CGDisplayModeGetWidth(changed) == CGDisplayModeGetWidth(other));
        CGDisplayModeRelease(changed);

        CGRestorePermanentDisplayConfiguration();
        CGDisplayModeRef restored = CGDisplayCopyDisplayMode(display);
        CHECK(4, CGDisplayModeGetWidth(restored) == w && CGDisplayModeGetHeight(restored) == h);
        CGDisplayModeRelease(restored);
        CGDisplayModeRelease(before);
        if (modes != NULL)
            CFRelease(modes);
    }
    printf("PASS\n");
    return 0;
}
