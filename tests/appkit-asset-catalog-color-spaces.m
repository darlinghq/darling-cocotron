// Copyright (C) 2026 Darling Developers
//
// Named colors of an asset catalog in each color space the reader decodes, and colors that refer to a system
// color. The catalog tests/fixtures/assetcatalog/Assets-colorspaces.car was compiled by the system's actool from
// our own input, tests/fixtures/assetcatalog/colorspaces.xcassets, so every expected value below is an authored
// value of that input (tier 2 black-box evidence: the codes and the system color reference were learned by
// comparing the compiled records with the authored values). The names and what they were authored as:
//  - c01_srgb: sRGB (0.1, 0.2, 0.3, 0.9), and a dark appearance value (0.7, 0.6, 0.5, 1)
//  - c02_display_p3: Display P3 (0.1, 0.2, 0.3, 0.9)
//  - c03_extended_srgb: extended sRGB (1.2, 0.2, 0.3, 0.9)
//  - c04_extended_linear_srgb: extended linear sRGB (0.1, 0.2, 0.3, 0.9)
//  - c05_gray_gamma_22: gray gamma 2.2 (0.4, alpha 0.8)
//  - c06_extended_gray: extended gray (0.4, alpha 0.8)
//  - c07_system_label, c08_system_pink, c09_system_control_bg: references to labelColor, systemPinkColor and
//    controlBackgroundColor
//  - test_every_space: each of the colors above is found and has the authored space and components (the dark
//    value under the Dark Aqua appearance);
//  - test_system_references: a reference gives the live system color of that name, in both appearances;
//  - test_system_reference_fallback: when the stored name is not a color getter of NSColor, the color stored
//    with the reference (what the name resolved to when the catalog was compiled, here sRGB 0, 0, 0, 0.847) is used.
//    The name in copies of the catalog is patched to "unkwnColor" (no such method) and to "new" (a class method
//    that returns an object but is not named like a color getter); a name "alloc", NUL, "Color" (which a string
//    comparison would take for a Color suffix, and a selector lookup for "alloc") makes the record unreadable.
// Usage: appkit-asset-catalog-color-spaces <path of Assets-colorspaces.car>
// Build: clang -framework AppKit appkit-asset-catalog-color-spaces.m (no ARC)
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

static BOOL near(CGFloat a, CGFloat b) {
    return fabs(a - b) < 0.002;
}

// A bundle in the temporary directory whose catalog is the given file's data.
static NSBundle *makeBundle(NSData *car, NSString *identifier, NSString **path) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"ColorSpacesFixture-%d-%@.bundle", getpid(), identifier]];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *error = nil;
    CHECK([fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                         attributes: nil error: &error], "create %s: %s", [dir UTF8String], [[error description] UTF8String]);
    CHECK([car writeToFile: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] options: 0 error: &error],
          "write the catalog (%lu bytes): %s", (unsigned long) [car length], [[error description] UTF8String]);
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            [@"org.darlinghq.test.colorspaces." stringByAppendingString: identifier], @"CFBundleIdentifier",
            @"ColorSpacesFixture", @"CFBundleName", @"BNDL", @"CFBundlePackageType", nil];
    CHECK([info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: NO], "write Info.plist");
    *path = dir;
    NSBundle *bundle = [NSBundle bundleWithPath: dir];
    CHECK([bundle pathForResource: @"Assets" ofType: @"car"] != nil, "the bundle %s finds its Assets.car", [dir UTF8String]);
    return bundle;
}

// A copy of the catalog in which the system color name `from` (stored with its length just before it) is replaced by the
// `length` bytes of `to`. The bytes of the old name past the new length stay behind the new name, which the reader ignores.
static NSData *patched(NSData *car, const char *from, const char *to, size_t length) {
    NSMutableData *copy = [[car mutableCopy] autorelease];
    uint8_t *at = memmem([copy bytes], [copy length], from, strlen(from));
    CHECK(at != NULL && length <= strlen(from), "patch %s", from);
    if (at != NULL && length <= strlen(from)) {
        uint8_t *bytes = [copy mutableBytes];
        size_t offset = (size_t) (at - bytes);
        bytes[offset - 4] = (uint8_t) length;
        memcpy(bytes + offset, to, length);
    }
    return copy;
}

static void expectSRGB(NSColor *color, CGFloat r, CGFloat g, CGFloat b, CGFloat a, const char *what) {
    NSColor *converted = [color colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    CHECK(converted != nil, "%s: converts to sRGB", what);
    if (converted == nil)
        return;
    CGFloat cr, cg, cb, ca;
    [converted getRed: &cr green: &cg blue: &cb alpha: &ca];
    CHECK(near(cr, r) && near(cg, g) && near(cb, b) && near(ca, a), "%s: %g %g %g %g, expected %g %g %g %g", what, cr, cg,
          cb, ca, r, g, b, a);
}

// The color's own CGColor is in the named color space with the given components (not converted).
static void expectStored(NSColor *color, CFStringRef space, const CGFloat *expected, size_t count, const char *what) {
    CGColorRef cg = [color CGColor];
    CHECK(cg != NULL, "%s: has a CGColor", what);
    if (cg == NULL)
        return;
    CFStringRef name = CGColorSpaceGetName(CGColorGetColorSpace(cg));
    CHECK(name != NULL && CFEqual(name, space), "%s: color space %s, expected %s", what,
          name ? [(NSString *) name UTF8String] : "none", [(NSString *) space UTF8String]);
    CHECK(CGColorGetNumberOfComponents(cg) == count, "%s: %zu components", what, CGColorGetNumberOfComponents(cg));
    if (CGColorGetNumberOfComponents(cg) != count)
        return;
    const CGFloat *components = CGColorGetComponents(cg);
    for (size_t i = 0; i < count; i++)
        CHECK(near(components[i], expected[i]), "%s: component %zu is %g, expected %g", what, i, components[i], expected[i]);
}

static void withAppearance(NSAppearanceName name, void (^block)(void)) {
    NSAppearance *saved = [NSAppearance currentAppearance];
    [NSAppearance setCurrentAppearance: [NSAppearance appearanceNamed: name]];
    block();
    [NSAppearance setCurrentAppearance: saved];
}

// Both colors are the same under the appearance.
static void expectSameColor(NSColor *color, NSColor *expected, const char *what) {
    NSColor *e = [expected colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
    CHECK(e != nil, "%s: reference converts", what);
    if (e != nil)
        expectSRGB(color, [e redComponent], [e greenComponent], [e blueComponent], [e alphaComponent], what);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: %s Assets-colorspaces.car\n", argv[0]);
            return 2;
        }
        NSData *car = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: argv[1]]];
        CHECK(car != nil, "read the catalog");
        NSString *path, *unknownPath, *noSuffixPath, *nulPath;
        NSBundle *bundle = makeBundle(car, @"main", &path);
        CHECK(bundle != nil, "bundle");

        // test_every_space
        NSColor *srgb = [NSColor colorNamed: @"c01_srgb" bundle: bundle];
        CHECK(srgb != nil, "c01_srgb found");
        if (srgb != nil) {
            withAppearance(NSAppearanceNameAqua, ^{ expectSRGB(srgb, 0.1, 0.2, 0.3, 0.9, "c01_srgb under Aqua"); });
            withAppearance(NSAppearanceNameDarkAqua, ^{ expectSRGB(srgb, 0.7, 0.6, 0.5, 1, "c01_srgb under Dark Aqua"); });
        }
        NSColor *p3 = [NSColor colorNamed: @"c02_display_p3" bundle: bundle];
        CHECK(p3 != nil, "c02_display_p3 found");
        if (p3 != nil) {
            NSColor *converted = [p3 colorUsingColorSpace: [NSColorSpace displayP3ColorSpace]];
            CGFloat r, g, b, a;
            [converted getRed: &r green: &g blue: &b alpha: &a];
            CHECK(near(r, 0.1) && near(g, 0.2) && near(b, 0.3) && near(a, 0.9), "c02_display_p3: %g %g %g %g", r, g, b, a);
        }
        NSColor *extendedSRGB = [NSColor colorNamed: @"c03_extended_srgb" bundle: bundle];
        CHECK(extendedSRGB != nil, "c03_extended_srgb found");
        if (extendedSRGB != nil) {
            const CGFloat expected[] = {1.2, 0.2, 0.3, 0.9};
            expectStored(extendedSRGB, kCGColorSpaceExtendedSRGB, expected, 4, "c03_extended_srgb");
        }
        NSColor *extendedLinear = [NSColor colorNamed: @"c04_extended_linear_srgb" bundle: bundle];
        CHECK(extendedLinear != nil, "c04_extended_linear_srgb found");
        if (extendedLinear != nil) {
            const CGFloat expected[] = {0.1, 0.2, 0.3, 0.9};
            expectStored(extendedLinear, kCGColorSpaceExtendedLinearSRGB, expected, 4, "c04_extended_linear_srgb");
        }
        NSColor *gray = [NSColor colorNamed: @"c05_gray_gamma_22" bundle: bundle];
        CHECK(gray != nil, "c05_gray_gamma_22 found");
        if (gray != nil) {
            CGFloat w, a;
            [[gray colorUsingColorSpaceName: NSCalibratedWhiteColorSpace] getWhite: &w alpha: &a];
            // The authored 0.4 is in a gamma 2.2 space; the conversion to calibrated white may move it.
            CHECK(w > 0.3 && w < 0.42 && near(a, 0.8), "c05_gray_gamma_22 white %g alpha %g", w, a);
        }
        NSColor *extendedGray = [NSColor colorNamed: @"c06_extended_gray" bundle: bundle];
        CHECK(extendedGray != nil, "c06_extended_gray found");
        if (extendedGray != nil) {
            const CGFloat expected[] = {0.4, 0.8};
            expectStored(extendedGray, kCGColorSpaceExtendedGray, expected, 2, "c06_extended_gray");
        }

        // test_system_references
        struct { NSString *name; SEL selector; } references[] = {
            {@"c07_system_label", @selector(labelColor)},
            {@"c08_system_pink", @selector(systemPinkColor)},
            {@"c09_system_control_bg", @selector(controlBackgroundColor)},
        };
        for (size_t i = 0; i < sizeof(references) / sizeof(references[0]); i++) {
            NSString *name = references[i].name;
            SEL selector = references[i].selector;
            NSColor *color = [NSColor colorNamed: name bundle: bundle];
            CHECK(color != nil, "%s found", [name UTF8String]);
            if (color == nil)
                continue;
            for (NSAppearanceName appearance in [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil])
                withAppearance(appearance, ^{
                    NSString *what = [NSString stringWithFormat: @"%@ under %@", name, appearance];
                    expectSameColor(color, [NSColor performSelector: selector], [what UTF8String]);
                });
        }

        // test_system_reference_fallback: names that are not usable color getters
        NSBundle *unknown = makeBundle(patched(car, "labelColor", "unkwnColor", 10), @"unknown", &unknownPath);
        NSBundle *noSuffix = makeBundle(patched(car, "labelColor", "new", 3), @"nosuffix", &noSuffixPath);
        NSBundle *withNUL = makeBundle(patched(car, "controlBackgroundColor", "alloc\0Color", 11), @"nul", &nulPath);
        NSColor *fromUnknown = [NSColor colorNamed: @"c07_system_label" bundle: unknown];
        NSColor *fromNoSuffix = [NSColor colorNamed: @"c07_system_label" bundle: noSuffix];
        CHECK(fromUnknown != nil && fromNoSuffix != nil, "patched references found");
        if (fromUnknown != nil)
            expectSRGB(fromUnknown, 0, 0, 0, 0.847, "reference to a method NSColor does not have");
        if (fromNoSuffix != nil)
            expectSRGB(fromNoSuffix, 0, 0, 0, 0.847, "reference to +new, which is not a color getter");
        // The name "alloc" followed by a NUL and "Color" ends in Color but would reach the selector +alloc: the malformed
        // record is not decoded, so the color is not found.
        CHECK([NSColor colorNamed: @"c09_system_control_bg" bundle: withNUL] == nil, "a name with a NUL is not decoded");

        NSFileManager *fm = [NSFileManager defaultManager];
        [fm removeItemAtPath: path error: NULL];
        [fm removeItemAtPath: unknownPath error: NULL];
        [fm removeItemAtPath: noSuffixPath error: NULL];
        [fm removeItemAtPath: nulPath error: NULL];
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS: named colors of every color space and system color references from an asset catalog");
    return 0;
}
