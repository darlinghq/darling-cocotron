// Copyright (C) 2026 Lubos Dolezel
//
// The size of a custom symbol of an application's asset catalog, as +[NSImage imageNamed:] and
// +[NSImage imageWithSymbolName:variableValue:] give it, and as -imageWithSymbolConfiguration: changes it.
// The catalog tests/fixtures/assetcatalog/Assets-symbols-actool.car was compiled by the system's actool from
// tests/fixtures/assetcatalog/symbols-actool.xcassets, whose four symbol sets are squares or rectangles:
//  - sq1: 50, 60 and 70 units square for the small, medium and large glyph size (content at a 100 point font),
//  - rect: 100 x 50, 120 x 60 and 140 x 70,
//  - orig: as sq1, with the rendering intent "original" (not a template image in the source),
//  - wts: the nine glyph weights, each a square of 31 + 5 * weight index units (+ 10 for medium, + 20 for large).
// Observed on macOS 26.7.3 (black-box, the same calls in a program run in an application bundle that holds the
// catalog); the sizes below are what it printed:
//  - every such image is a template, whatever the rendering intent, 10 x 10 for sq1 and orig and 18 x 10 for
//    rect when there is no configuration (13 points, regular weight, medium scale);
//  - a point size, scale and text style change the size: the content (the units over 100 times the point size)
//    rounded up, plus 1 point on each side for every 14.6 points of the point size, rounded;
//  - the weight picks the nearest glyph weight (as a comparison of doubles: -0.5 between light and thin goes to light,
//    0.35 between semibold and bold to semibold);
//  - -imageWithSymbolConfiguration: replaces the configuration, it does not merge into the one the image has.
// The expected sizes are those measurements; the cases the model of the padding gets one point wrong (a handful
// of 612 measured) are not used here.
// Regenerate the catalog with: actool --compile <dir> --platform macosx --minimum-deployment-target 10.15 \
//     tests/fixtures/assetcatalog/symbols-actool.xcassets  (Assets.car, renamed)
// Usage: appkit-nsimage-symbol-name-catalog-actool <Assets-symbols-actool.car>
// Build: clang -framework AppKit appkit-nsimage-symbol-name-catalog-actool.m (no ARC)
// Exit codes: 5 the selector is missing, 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static BOOL sizeIs(NSImage *image, CGFloat width, CGFloat height) {
    return image != nil && fabs([image size].width - width) < 0.01 && fabs([image size].height - height) < 0.01;
}

#define CHECK_SIZE(image, w, h) do { \
    NSImage *checked = (image); \
    if (!sizeIs(checked, (w), (h))) { \
        fprintf(stderr, "FAIL line %d: %s is %gx%g, expected %gx%g\n", __LINE__, #image, \
                checked ? [checked size].width : -1, checked ? [checked size].height : -1, (double) (w), (double) (h)); \
        failures++; \
    } } while (0)

static NSImage *configured(NSImage *image, CGFloat pointSize, NSFontWeight weight, NSImageSymbolScale scale) {
    return [image imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPointSize: pointSize weight: weight scale: scale]];
}

static void test_default_size(void) {
    NSImage *sq1 = [NSImage imageNamed: @"sq1"];
    CHECK_SIZE(sq1, 10, 10);
    CHECK([sq1 isTemplate]);
    CHECK([sq1 symbolConfiguration] != nil);
    CHECK([[sq1 representations] count] == 1);

    CHECK_SIZE([NSImage imageWithSymbolName: @"sq1" variableValue: 0.5], 10, 10);
    CHECK([[NSImage imageWithSymbolName: @"sq1" variableValue: 0.5] isTemplate]);
    CHECK_SIZE([NSImage imageNamed: @"rect"], 18, 10);
    CHECK([[NSImage imageNamed: @"rect"] isTemplate]);

    // The set whose rendering intent is "original" is a template too.
    NSImage *orig = [NSImage imageNamed: @"orig"];
    CHECK_SIZE(orig, 10, 10);
    CHECK([orig isTemplate]);
    CHECK_SIZE([NSImage imageWithSymbolName: @"orig" variableValue: 1], 10, 10);
    CHECK([[NSImage imageWithSymbolName: @"orig" variableValue: 1] isTemplate]);

    // A copy keeps the symbol: it still resizes for a configuration.
    NSImage *copy = [[sq1 copy] autorelease];
    CHECK_SIZE(copy, 10, 10);
    CHECK_SIZE(configured(copy, 20, NSFontWeightRegular, NSImageSymbolScaleMedium), 14, 14);

    CHECK([NSImage imageNamed: @"no.such.symbol"] == nil);
}

// Pixels the image covers when drawn at its size into a bitmap of the same size.
static void test_drawing(void) {
    NSImage *image = [NSImage imageNamed: @"sq1"];
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 10 pixelsHigh: 10
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: 0 bitsPerPixel: 0] autorelease];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: bitmap]];
    [image drawInRect: NSMakeRect(0, 0, 10, 10) fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
    [NSGraphicsContext restoreGraphicsState];
    // The 7.8 point square is centred: pixels 1 to 8 are covered, the outer ring is empty (macOS: 1 to 8 on both axes).
    CHECK([[bitmap colorAtX: 5 y: 5] alphaComponent] > 0.95);
    CHECK([[bitmap colorAtX: 1 y: 1] alphaComponent] > 0.5);
    CHECK([[bitmap colorAtX: 8 y: 8] alphaComponent] > 0.5);
    for (int i = 0; i < 10; i++) {
        CHECK([[bitmap colorAtX: 0 y: i] alphaComponent] < 0.01);
        CHECK([[bitmap colorAtX: 9 y: i] alphaComponent] < 0.01);
        CHECK([[bitmap colorAtX: i y: 0] alphaComponent] < 0.01);
        CHECK([[bitmap colorAtX: i y: 9] alphaComponent] < 0.01);
    }
}

static void test_point_size_and_scale(void) {
    NSImage *sq1 = [NSImage imageNamed: @"sq1"];
    NSImage *rect = [NSImage imageNamed: @"rect"];
    // Measured sizes: point size, then the small, medium and large scale, for sq1 (a square) and for rect (its width and
    // height; the heights are the squares' sizes of the 60 unit rows, the widths twice the content).
    static const struct { int pointSize, small, medium, large, rectSmall, rectMedium, rectLarge, rectHeightMedium; } rows[] = {
        { 4, 2, 3, 3, 4, 5, 6, 3 }, { 10, 7, 8, 9, 12, 14, 16, 8 }, { 16, 10, 12, 14, 18, 22, 25, 12 },
        { 22, 15, 18, 20, 26, 31, 35, 18 }, { 28, 18, 21, 24, 32, 38, 44, 21 }, { 34, 21, 25, 28, 38, 45, 52, 25 },
        { 40, 26, 30, 34, 46, 54, 62, 30 },
    };
    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        CGFloat pt = rows[i].pointSize;
        NSImage *small = configured(sq1, pt, NSFontWeightRegular, NSImageSymbolScaleSmall);
        NSImage *medium = configured(sq1, pt, NSFontWeightRegular, NSImageSymbolScaleMedium);
        NSImage *large = configured(sq1, pt, NSFontWeightRegular, NSImageSymbolScaleLarge);
        CHECK_SIZE(small, rows[i].small, rows[i].small);
        CHECK_SIZE(medium, rows[i].medium, rows[i].medium);
        CHECK_SIZE(large, rows[i].large, rows[i].large);
        CHECK([small isTemplate] && [medium isTemplate] && [large isTemplate]);
        CHECK([medium symbolConfiguration] != nil);
        CHECK_SIZE(configured(rect, pt, NSFontWeightRegular, NSImageSymbolScaleSmall), rows[i].rectSmall, rows[i].small);
        CHECK_SIZE(configured(rect, pt, NSFontWeightRegular, NSImageSymbolScaleMedium), rows[i].rectMedium, rows[i].rectHeightMedium);
        CHECK_SIZE(configured(rect, pt, NSFontWeightRegular, NSImageSymbolScaleLarge), rows[i].rectLarge, rows[i].large);
    }
    // No scale given: the medium one; no point size given: 13.
    CHECK_SIZE([sq1 imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPointSize: 22 weight: NSFontWeightRegular]], 18, 18);
    CHECK_SIZE([sq1 imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithScale: NSImageSymbolScaleSmall]], 9, 9);
    CHECK_SIZE([sq1 imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithScale: NSImageSymbolScaleLarge]], 12, 12);
}

static void test_text_styles(void) {
    NSImage *sq1 = [NSImage imageNamed: @"sq1"];
    NSImage *rect = [NSImage imageNamed: @"rect"];
    NSFontTextStyle styles[] = { NSFontTextStyleLargeTitle, NSFontTextStyleTitle1, NSFontTextStyleTitle2, NSFontTextStyleTitle3,
        NSFontTextStyleHeadline, NSFontTextStyleSubheadline, NSFontTextStyleBody, NSFontTextStyleCallout,
        NSFontTextStyleFootnote, NSFontTextStyleCaption1, NSFontTextStyleCaption2 };
    // Measured: rect at each style (medium), then sq1 at the large scale.
    static const int rectWidth[] = { 36, 31, 23, 20, 18, 16, 18, 17, 14, 14, 14 };
    static const int rectHeight[] = { 20, 18, 13, 11, 10, 9, 10, 10, 8, 8, 8 };
    static const int largeSquare[] = { 23, 20, 14, 13, 12, 10, 12, 11, 9, 9, 9 };
    for (size_t i = 0; i < sizeof(styles) / sizeof(styles[0]); i++) {
        CHECK_SIZE([rect imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithTextStyle: styles[i]]],
                   rectWidth[i], rectHeight[i]);
        CHECK_SIZE([sq1 imageWithSymbolConfiguration:
                [NSImageSymbolConfiguration configurationWithTextStyle: styles[i] scale: NSImageSymbolScaleLarge]],
                   largeSquare[i], largeSquare[i]);
    }
}

static void test_weights(void) {
    NSImage *wts = [NSImage imageNamed: @"wts"];
    CHECK_SIZE(wts, 10, 10);   // the regular medium glyph at 13 points
    // The square of the glyph of weight index i (0 ultralight to 8 black) is 31 + 5 * i units for the small scale, 10 more for the
    // medium and 20 more for the large. At 99 points each side adds padding 14. Measured widths by requested weight, medium scale.
    const struct { NSFontWeight weight; int medium; } rows[] = {
        { NSFontWeightUltraLight, 55 }, { NSFontWeightThin, 60 }, { NSFontWeightLight, 65 }, { NSFontWeightRegular, 70 },
        { NSFontWeightMedium, 75 }, { NSFontWeightSemibold, 80 }, { NSFontWeightBold, 85 }, { NSFontWeightHeavy, 90 },
        { NSFontWeightBlack, 95 },
        // between two weights: the nearer one
        { -0.7, 60 }, { -0.5, 65 }, { 0.1, 70 }, { 0.35, 80 }, { 0.5, 90 },
    };
    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        CHECK_SIZE(configured(wts, 99, rows[i].weight, NSImageSymbolScaleMedium), rows[i].medium, rows[i].medium);
        CHECK_SIZE(configured(wts, 99, rows[i].weight, NSImageSymbolScaleSmall), rows[i].medium - 10, rows[i].medium - 10);
        CHECK_SIZE(configured(wts, 99, rows[i].weight, NSImageSymbolScaleLarge), rows[i].medium + 10, rows[i].medium + 10);
    }
}

// -imageWithSymbolConfiguration: starts from the symbol again each time.
static void test_replacement(void) {
    NSImage *sq1 = [NSImage imageNamed: @"sq1"];
    NSImage *bigger = [sq1 imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithPointSize: 30 weight: NSFontWeightRegular]];
    CHECK_SIZE(bigger, 22, 22);
    // The 30 points do not survive a configuration that has only a scale, and a configuration that has no size at all
    // gives the default size.
    CHECK_SIZE([bigger imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithScale: NSImageSymbolScaleLarge]], 12, 12);
    CHECK_SIZE([bigger imageWithSymbolConfiguration: [NSImageSymbolConfiguration configurationWithPointSize: 20 weight: NSFontWeightRegular]], 14, 14);
    CHECK_SIZE([bigger imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithPaletteColors: [NSArray arrayWithObject: [NSColor redColor]]]], 10, 10);
    // A configuration merged by the caller is applied as a whole.
    NSImageSymbolConfiguration *both = [[NSImageSymbolConfiguration configurationWithPointSize: 30 weight: NSFontWeightRegular]
            configurationByApplyingConfiguration: [NSImageSymbolConfiguration configurationWithScale: NSImageSymbolScaleLarge]];
    CHECK_SIZE([sq1 imageWithSymbolConfiguration: both], 25, 25);
    CHECK([[sq1 imageWithSymbolConfiguration: both] symbolConfiguration] == both);
}

// The main bundle of this process, a copy of the program inside an application bundle with the catalog.
static void test_main_bundle(void) {
    if (![NSImage respondsToSelector: @selector(imageWithSymbolName:variableValue:)]) {
        fputs("+[NSImage imageWithSymbolName:variableValue:] is missing\n", stderr);
        exit(5);
    }
    test_default_size();
    test_drawing();
    test_point_size_and_scale();
    test_text_styles();
    test_weights();
    test_replacement();
}
static void run_in_application(const char *car) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"SymbolCatalogActool-%d.app", getpid()]];
    NSString *macos = [dir stringByAppendingPathComponent: @"Contents/MacOS"];
    [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.symbolcatalogactool", @"CFBundleIdentifier", @"SymbolCatalogActool", @"CFBundleName",
            @"SymbolCatalogActool", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    NSString *executable = [macos stringByAppendingPathComponent: @"SymbolCatalogActool"];
    [fm copyItemAtPath: [[NSBundle mainBundle] executablePath] toPath: executable error: NULL];
    // The application's report comes back through a pipe: its stderr is not always the parent's.
    NSPipe *pipe = [NSPipe pipe];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath: executable];
    [task setArguments: [NSArray arrayWithObject: @"--main-bundle"]];
    [task setStandardError: pipe];
    [task launch];
    NSData *report = [[pipe fileHandleForReading] readDataToEndOfFile];
    [task waitUntilExit];
    if ([task terminationStatus] != 0) {
        fwrite([report bytes], 1, [report length], stderr);
        fprintf(stderr, "FAIL: the application process exited with status %d\n", [task terminationStatus]);
        failures++;
    }
    [fm removeItemAtPath: dir error: NULL];
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    if (argc > 1 && strcmp(argv[1], "--main-bundle") == 0) {
        test_main_bundle();
        [pool release];
        return failures != 0;
    }
    if (argc < 2) {
        fprintf(stderr, "usage: appkit-nsimage-symbol-name-catalog-actool <Assets-symbols-actool.car>\n");
        return 2;
    }
    run_in_application(argv[1]);
    if (failures == 0)
        puts("PASS appkit-nsimage-symbol-name-catalog-actool");
    [pool release];
    return failures != 0;
}
