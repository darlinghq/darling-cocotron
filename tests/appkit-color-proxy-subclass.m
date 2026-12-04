/*
 * Copyright (C) 2026 Darling Developers
 *
 * Regression test for +contentBackgroundColor and +scrubberTexturedBackgroundColor.
 */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

@interface NSColor (ProxySubclassTestCompat)
+ (NSColor *) contentBackgroundColor;
+ (NSColor *) scrubberTexturedBackgroundColor;
@end

static int gFailures = 0;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            gFailures++; \
            printf("FAIL line %d: ", __LINE__); \
            printf(__VA_ARGS__); \
            printf("\n"); \
        } \
    } while (0)

static BOOL near(CGFloat a, CGFloat b, CGFloat tol) {
    return fabs((double)(a - b)) <= (double)tol;
}

static BOOL checkRGBA(NSColor *c, CGFloat er, CGFloat eg, CGFloat eb, CGFloat ea) {
    if (c == nil)
        return NO;
    CGFloat r = -1, g = -1, b = -1, a = -1;
    [c getRed: &r green: &g blue: &b alpha: &a];
    return near(r, er, 0.002) && near(g, eg, 0.002) &&
           near(b, eb, 0.002) && near(a, ea, 0.002);
}

static void testNewSystemColors(void) {
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
    NSColor *contentBg = [NSColor contentBackgroundColor];
    CHECK(contentBg != nil, "contentBackgroundColor non-nil");
    CHECK([contentBg type] == NSColorTypeCatalog, "contentBackgroundColor is catalog color");
    CHECK([[contentBg catalogNameComponent] isEqualToString: @"System"], "contentBackgroundColor catalog");
    CHECK([[contentBg colorNameComponent] isEqualToString: @"contentBackgroundColor"], "contentBackgroundColor name");
    // black-box observation on macOS 26.7.3 and 10.14.4: contentBackgroundColor is white in Aqua, 0.1176 gray in Dark Aqua
    CHECK(checkRGBA([contentBg colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 1.0, 1.0, 1.0, 1.0),
          "contentBackgroundColor light sRGB");

    // macOS returns a pattern color here; no pattern image exists in Darling, so the color is a flat dynamic catalog
    // color and only its existence and catalog name are pinned.
    NSColor *scrubberBg = [NSColor scrubberTexturedBackgroundColor];
    CHECK(scrubberBg != nil, "scrubberTexturedBackgroundColor non-nil");
    CHECK([scrubberBg type] == NSColorTypePattern ||
          [[scrubberBg colorNameComponent] isEqualToString: @"scrubberTexturedBackgroundColor"],
          "scrubberTexturedBackgroundColor name or pattern");

    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
    CHECK(checkRGBA([contentBg colorUsingColorSpace: [NSColorSpace sRGBColorSpace]], 0.118, 0.118, 0.118, 1.0),
          "contentBackgroundColor dark sRGB");
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        testNewSystemColors();
    }
    if (gFailures > 0) {
        printf("FAIL: %d failure(s)\n", gFailures);
        return 1;
    }
    printf("PASS: appkit-color-proxy-subclass\n");
    return 0;
}
