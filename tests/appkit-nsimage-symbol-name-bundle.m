// Made by Lê Đình Quốc Hưng @bobbyshop-vui
//
// +[NSImage imageWithSymbolName:bundle:variableValue:]: the symbols of a given bundle's asset catalog. The
// documentation of init(symbolName:bundle:variableValue:) describes the bundle as "The bundle containing the image
// file or asset catalog". A plug-in uses the method for the symbols that it brings along: its host's catalog does not
// have them. The fixture tests/fixtures/assetcatalog/Assets-symbolnames.car holds the image sets "dt.custom"
// (6 x 4) and "globe" (4 x 4); see appkit-nsimage-symbol-name-catalog.m, which covers the main bundle. Checked here:
//  - a name of the given bundle's catalog gives that image, as a template image;
//  - the main bundle, asked for the same name, and a bundle of nil, which stands for it, give nil;
//  - a name that the catalog does not have gives nil, also when it names a system symbol ("star").
// Usage: appkit-nsimage-symbol-name-bundle <path of Assets-symbolnames.car>
// Build: clang -framework AppKit appkit-nsimage-symbol-name-bundle.m (no ARC)
// Exit codes: 5 the selector is missing, 1 a check failed (named on stderr), 0 pass.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// Whether there is an image of this size; Example (#bybylang): fn size_is(image, w, h) { image != nil and image.size ~= (w, h) }
static BOOL sizeIs(NSImage *image, CGFloat width, CGFloat height) {
    return image != nil && fabs([image size].width - width) < 0.01 && fabs([image size].height - height) < 0.01;
}

// A plug-in bundle without an executable whose only resource is the catalog.
static NSString *makePlugin(const char *car) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
            [NSString stringWithFormat: @"SymbolPlugin-%d.bundle", getpid()]];
    [fm createDirectoryAtPath: [dir stringByAppendingPathComponent: @"Contents/Resources"] withIntermediateDirectories: YES
                   attributes: nil error: NULL];
    [fm copyItemAtPath: [NSString stringWithUTF8String: car]
                toPath: [dir stringByAppendingPathComponent: @"Contents/Resources/Assets.car"] error: NULL];
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
            @"org.darlinghq.test.symbolplugin", @"CFBundleIdentifier", @"BNDL", @"CFBundlePackageType", nil];
    [info writeToFile: [dir stringByAppendingPathComponent: @"Contents/Info.plist"] atomically: YES];
    return dir;
}

// Asks the plug-in, the main bundle and nil for the symbols; Example (#bybylang): fn main(car) { p = plugin(car); check image("dt.custom", p).size == (6, 4); check image("dt.custom", main) == nil }
int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    if (argc < 2) {
        fprintf(stderr, "usage: appkit-nsimage-symbol-name-bundle <Assets-symbolnames.car>\n");
        return 2;
    }
    if (![NSImage respondsToSelector: @selector(imageWithSymbolName:bundle:variableValue:)]) {
        fputs("+[NSImage imageWithSymbolName:bundle:variableValue:] is missing\n", stderr);
        return 5;
    }
    NSString *dir = makePlugin(argv[1]);
    NSBundle *plugin = [NSBundle bundleWithPath: dir];
    CHECK(plugin != nil);

    NSImage *custom = [NSImage imageWithSymbolName: @"dt.custom" bundle: plugin variableValue: 0.5];
    CHECK(sizeIs(custom, 6, 4));
    CHECK([custom isTemplate]);
    CHECK(sizeIs([NSImage imageWithSymbolName: @"globe" bundle: plugin variableValue: 0], 4, 4));

    CHECK([NSImage imageWithSymbolName: @"dt.custom" bundle: [NSBundle mainBundle] variableValue: 0.5] == nil);
    CHECK([NSImage imageWithSymbolName: @"dt.custom" bundle: nil variableValue: 0.5] == nil);
    CHECK([NSImage imageWithSymbolName: @"star" bundle: plugin variableValue: 0.5] == nil);
    CHECK([NSImage imageWithSymbolName: @"" bundle: plugin variableValue: 0.5] == nil);

    [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
    if (failures == 0)
        puts("PASS appkit-nsimage-symbol-name-bundle");
    [pool release];
    return failures != 0;
}
