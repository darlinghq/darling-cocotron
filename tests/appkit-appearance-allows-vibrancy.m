// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
//
// NSAppearance's public readonly allowsVibrancy: YES for the vibrant appearances, NO for Aqua, Dark Aqua and the
// high contrast variants of those; unknown names have no appearance to ask.
// The property and its meaning come from the public documentation of NSAppearance. The high-contrast variants of
// the vibrant appearances answer NO on macOS 10.14.4 (a QUIRK, test_quirk_high_contrast_vibrant_is_not_vibrant; macOS
// 26.7.3 answers YES, the older answer is followed). This test runs unchanged on macOS 10.14.4.
// Build: clang -fno-objc-arc -framework Foundation -framework AppKit appkit-appearance-allows-vibrancy.m
// No display needed. Prints PASS/FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static void checkVibrancy(NSAppearanceName name, BOOL vibrant)
{
    NSAppearance *appearance = [NSAppearance appearanceNamed:name];
    expect(appearance != nil && [appearance allowsVibrancy] == vibrant, "%s allowsVibrancy is %s", [name UTF8String],
           vibrant ? "YES" : "NO");
}

int main(void)
{
    @autoreleasepool {
        checkVibrancy(NSAppearanceNameVibrantLight, YES);
        checkVibrancy(NSAppearanceNameVibrantDark, YES);
        checkVibrancy(NSAppearanceNameAccessibilityHighContrastVibrantLight, NO);  // test_quirk_high_contrast_vibrant_is_not_vibrant
        checkVibrancy(NSAppearanceNameAccessibilityHighContrastVibrantDark, NO);  // test_quirk_high_contrast_vibrant_is_not_vibrant
        checkVibrancy(NSAppearanceNameAqua, NO);
        checkVibrancy(NSAppearanceNameDarkAqua, NO);
        checkVibrancy(NSAppearanceNameAccessibilityHighContrastAqua, NO);
        checkVibrancy(NSAppearanceNameAccessibilityHighContrastDarkAqua, NO);
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
