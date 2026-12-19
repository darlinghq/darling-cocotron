// Copyright (C) 2026 Lubos Dolezel
//
// CGShieldingWindowLevel() is the level of the window that shields a captured display. Observed: macOS 10.14.4 returns
// kCGMaximumWindowLevel - 2 (macOS 26.7.3 one lower), i.e. above every other named level and below the cursor level.
#import <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

int main(void) {
    CGWindowLevel level = CGShieldingWindowLevel();
    CGWindowLevel maximum = CGWindowLevelForKey(kCGMaximumWindowLevelKey);
    CHECK(level == maximum - 2 || level == maximum - 3, "level is the maximum minus two (10.14) or three (26)");
    CHECK(level > CGWindowLevelForKey(kCGScreenSaverWindowLevelKey), "above the screen saver");
    CHECK(level > CGWindowLevelForKey(kCGAssistiveTechHighWindowLevelKey), "above assistive technology");
    CHECK(level < CGWindowLevelForKey(kCGCursorWindowLevelKey), "below the cursor");
    printf(failures ? "FAIL (%d)\n" : "PASS\n", failures);
    return failures != 0;
}
