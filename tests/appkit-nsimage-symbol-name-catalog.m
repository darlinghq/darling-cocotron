// Copyright (C) 2026 Darling Developers
//
// +[NSImage imageWithSymbolName:variableValue:] for a symbol of the application's own: an image set of the main
// bundle's asset catalog. The fixture tests/fixtures/assetcatalog/Assets-symbolnames.car is written by
// make-symbol-names-car.py (by hand, not by actool): two uncompressed bitmap image sets, "dt.custom" (6 x 4, blue)
// and "globe" (4 x 4, red), the name of a symbol Darling draws itself. They are not symbols; a catalog compiled from a
// custom symbol set holds symbol renditions, which this reader finds as well (checked by hand with a catalog
// from actool). The test runs a copy of itself as the executable of an application
// bundle that holds the catalog.
// Observed on macOS 26.7.3 with a catalog compiled by actool from a custom symbol set into an application
// bundle: +imageWithSymbolName:variableValue: gives the catalog's symbol for its name as a template image (the
// image +imageNamed: gives for the name too), and nil for a system symbol name and for a name the catalog does
// not have; the system symbol method never consults the catalog. Pinned here:
//  - a name that is an image set of the catalog gives that image (its size, its bitmap representations), as a
//    template image, and -imageWithSymbolConfiguration: keeps its representations;
//  - such a name wins over a drawn symbol of the same name ("globe"), while the system symbol method, given the
//    same name, still gives the drawing;
//  - QUIRK: a name that is not in the catalog ('star') gives the system symbol image, and a name that is neither
//    gives the generic placeholder: a drawn representation, a template. macOS answers nil for both; Darling keeps
//    the answer this method always gave (placeholder pins, not documented behaviour);
//  - an empty name gives nil.
// Usage: appkit-nsimage-symbol-name-catalog <path of Assets-symbolnames.car>
// Build: clang -framework AppKit appkit-nsimage-symbol-name-catalog.m (no ARC)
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

static BOOL hasBitmap(NSImage *image, NSInteger width, NSInteger height) {
    for (NSImageRep *rep in [image representations])
        if ([rep isKindOfClass: [NSBitmapImageRep class]] && [rep pixelsWide] == width && [rep pixelsHigh] == height)
            return YES;
    return NO;
}

// Whether every representation is a drawn one (the generic placeholder or a symbol drawing).
static BOOL onlyDrawn(NSImage *image) {
    if ([[image representations] count] == 0)
        return NO;
    for (NSImageRep *rep in [image representations])
        if (![rep isKindOfClass: [NSCustomImageRep class]])
            return NO;
    return YES;
}

static BOOL sameSize(NSImage *a, NSImage *b) {
    return a != nil && b != nil && fabs([a size].width - [b size].width) < 0.5 && fabs([a size].height - [b size].height) < 0.5;
}

static void test_catalog_names(void) {
    NSImage *custom = [NSImage imageWithSymbolName: @"dt.custom" variableValue: 0.5];
    CHECK(sizeIs(custom, 6, 4));
    CHECK(hasBitmap(custom, 6, 4));
    CHECK(!onlyDrawn(custom));
    CHECK([custom isTemplate]);  // the catalog does not mark this image set as a template

    NSImage *configured = [custom imageWithSymbolConfiguration:
            [NSImageSymbolConfiguration configurationWithScale: NSImageSymbolScaleLarge]];
    CHECK(sizeIs(configured, 6, 4));
    CHECK(hasBitmap(configured, 6, 4));
    CHECK([configured isTemplate]);

    // The catalog wins over a symbol Darling draws; the system symbol method does not consult it.
    NSImage *globe = [NSImage imageWithSymbolName: @"globe" variableValue: 0];
    CHECK(sizeIs(globe, 4, 4));
    CHECK(hasBitmap(globe, 4, 4));
    CHECK(!onlyDrawn(globe));
    CHECK([globe isTemplate]);
    NSImage *system = [NSImage imageWithSystemSymbolName: @"globe" variableValue: 0 accessibilityDescription: nil];
    CHECK(system != nil && onlyDrawn(system));
    NSImage *system_custom = [NSImage imageWithSystemSymbolName: @"dt.custom" accessibilityDescription: nil];
    CHECK(system_custom == nil || onlyDrawn(system_custom));
}

static void test_system_names(void) {
    NSImage *star = [NSImage imageWithSymbolName: @"star" variableValue: 0.5];
    NSImage *system = [NSImage imageWithSystemSymbolName: @"star" variableValue: 0.5 accessibilityDescription: nil];
    CHECK(star != nil && system != nil);
    CHECK(onlyDrawn(star));
    CHECK([star isTemplate]);
    CHECK(sameSize(star, system));

    NSImage *missing = [NSImage imageWithSymbolName: @"no.such.symbol" variableValue: 0.5];
    NSImage *placeholder = [NSImage imageWithSystemSymbolName: @"no.such.symbol" variableValue: 0.5
                                     accessibilityDescription: nil];
    CHECK(missing != nil && placeholder != nil);
    CHECK(onlyDrawn(missing));
    CHECK([missing isTemplate]);
    CHECK(sameSize(missing, placeholder));

    CHECK([NSImage imageWithSymbolName: @"" variableValue: 0.5] == nil);
}

// The main bundle of this process, a copy of the program inside an application bundle with the catalog.
static void test_main_bundle(void) {
    if (![NSImage respondsToSelector: @selector(imageWithSymbolName:variableValue:)]) {
        fputs("+[NSImage imageWithSymbolName:variableValue:] is missing\n", stderr);
        exit(5);
    }
    test_catalog_names();
    test_system_names();
}

static void run_in_application(const char *car) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"SymbolCatalogApp-%d.app", getpid()]];
    NSString *macos = [dir stringByAppendingPathComponent: @"Contents/MacOS"];
    [fm createDirectoryAtPath: macos withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.symbolcatalog", @"CFBundleIdentifier", @"SymbolCatalogApp", @"CFBundleName",
            @"SymbolCatalogApp", @"CFBundleExecutable", @"APPL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    NSString *executable = [macos stringByAppendingPathComponent: @"SymbolCatalogApp"];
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
        fprintf(stderr, "usage: appkit-nsimage-symbol-name-catalog <Assets-symbolnames.car>\n");
        return 2;
    }
    run_in_application(argv[1]);
    if (failures == 0)
        puts("PASS appkit-nsimage-symbol-name-catalog");
    [pool release];
    return failures != 0;
}
