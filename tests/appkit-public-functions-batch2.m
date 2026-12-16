/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// NSCountWindows, NSWindowList, NSNumberOfColorComponents and
// NSAccessibilitySetMayContainProtectedContent resolve in Darling's AppKit, and
// behave as documented where that needs no window server.
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void expect(BOOL condition, const char *label)
{
    printf("%s %s\n", condition ? "PASS" : "FAIL", label);
    failures += !condition;
}

int main(void)
{
    @autoreleasepool {
        const char *names[] = { "NSCountWindows", "NSWindowList", "NSNumberOfColorComponents",
                                "NSAccessibilitySetMayContainProtectedContent" };
        for (int i = 0; i < 4; i++) {
            void *sym = dlsym(RTLD_DEFAULT, names[i]);
            Dl_info info;
            BOOL ok = sym != NULL && dladdr(sym, &info) && info.dli_fname != NULL
                      && strstr(info.dli_fname, "AppKit") != NULL;
            char label[128];
            snprintf(label, sizeof label, "%s resolves to AppKit", names[i]);
            expect(ok, label);
        }

        expect(NSNumberOfColorComponents(NSCalibratedWhiteColorSpace) == 1, "calibrated white 1");
        expect(NSNumberOfColorComponents(NSDeviceWhiteColorSpace) == 1, "device white 1");
        expect(NSNumberOfColorComponents(NSCalibratedBlackColorSpace) == 1, "calibrated black 1");
        expect(NSNumberOfColorComponents(NSDeviceBlackColorSpace) == 1, "device black 1");
        expect(NSNumberOfColorComponents(NSCalibratedRGBColorSpace) == 3, "calibrated RGB 3");
        expect(NSNumberOfColorComponents(NSDeviceRGBColorSpace) == 3, "device RGB 3");
        expect(NSNumberOfColorComponents(NSDeviceCMYKColorSpace) == 4, "device CMYK 4");
        expect(NSNumberOfColorComponents(@"NoSuchColorSpace") == 0, "unknown name 0");

        expect(NSAccessibilitySetMayContainProtectedContent(YES) == YES, "protected content returns YES");

        // No NSApplication is created. Both functions cover this application only (macOS 26.7.3), so other
        // applications' windows do not count; compare with the same source.
        NSArray *numbers = [NSWindow windowNumbersWithOptions: 0];
        NSInteger count = -1;
        NSCountWindows(&count);
        expect(count == (NSInteger) [numbers count], "NSCountWindows matches windowNumbersWithOptions");
        NSInteger list[3] = { -7, -7, -7 };
        NSWindowList(2, list);
        NSInteger i, filled = MIN(2, (NSInteger) [numbers count]);
        for (i = 0; i < 3; i++) {
            NSInteger want = i < filled ? [[numbers objectAtIndex: i] integerValue] : -7;
            expect(list[i] == want, "NSWindowList fills the first min(2, count) numbers and nothing else");
        }
        list[0] = list[1] = list[2] = -7;
        NSWindowList(0, list);
        expect(list[0] == -7 && list[1] == -7 && list[2] == -7, "NSWindowList size 0 writes nothing");
        NSWindowList(-1, list);
        expect(list[0] == -7 && list[1] == -7 && list[2] == -7, "NSWindowList negative size writes nothing");
        // Ordering and panels are not checked: they need a window server.
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
