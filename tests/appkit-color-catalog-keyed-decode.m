// CFLAGS: -framework Foundation -framework AppKit
//
// Copyright (C) 2026 Lubos Dolezel
//
// Contract: a catalog color (named color) read from a keyed archive stands
// for the named color of the named list as the running system defines it;
// the color value archived next to the names is only a fallback for names the
// system does not know. A color the nib compiler saved for another
// appearance or version of the system must therefore not replace the live
// system color. Prints PASS or FAIL.
//
// Darling's own addition, not a macOS behaviour: the first system color that
// falls back is logged, once per process and without its name.
//
// A known name is known however it is asked for: also one that only the display
// has, and before its class method has run.
#import <AppKit/AppKit.h>
#include <unistd.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static id uid(int n) { return @{@"CF$UID": @(n)}; }

// A catalog color archived with the given names and a gray fallback.
static NSColor *decodeCatalogColor(NSString *list, NSString *name, double fallbackWhite) {
    NSString *white = [NSString stringWithFormat:@"%g 1", fallbackWhite];
    NSMutableData *whiteData = [[white dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [whiteData appendBytes:"\0" length:1];
    NSDictionary *archive = @{
        @"$archiver": @"NSKeyedArchiver", @"$version": @100000,
        @"$top": @{@"root": uid(1)},
        @"$objects": @[
            @"$null",
            @{@"$class": uid(5), @"NSColorSpace": @6, @"NSCatalogName": uid(2), @"NSColorName": uid(3), @"NSColor": uid(4)},
            list, name,
            @{@"$class": uid(5), @"NSColorSpace": @3, @"NSWhite": whiteData},
            @{@"$classname": @"NSColor", @"$classes": @[@"NSColor", @"NSObject"]},
        ],
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:archive format:NSPropertyListXMLFormat_v1_0 options:0 error:NULL];
    return [NSKeyedUnarchiver unarchiveObjectWithData:data];
}

static double gray(NSColor *c) {
    NSColor *g = [c colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
    return [g redComponent];
}

#ifdef DARLING
// The lines about a fallback that reached the file stderr was redirected to.
static NSArray *fallbackLines(const char *path) {
    fflush(stderr);
    NSString *log = [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:path]
                                              encoding:NSUTF8StringEncoding error:NULL];
    CHECK(log != nil, "log not readable");
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
        if ([line rangeOfString:@"archived value"].location != NSNotFound) [lines addObject:line];
    }
    return lines;
}
#endif

// The decoded color stands for the live one; live is asked for after decoding.
static void expectLive(NSColor *decoded, NSColor *live, const char *what) {
    NSColor *d = [decoded colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
    NSColor *l = [live colorUsingColorSpace:[NSColorSpace genericRGBColorSpace]];
    CHECK(d != nil && l != nil && fabs([d redComponent] - [l redComponent]) < 0.01
              && fabs([d greenComponent] - [l greenComponent]) < 0.01
              && fabs([d blueComponent] - [l blueComponent]) < 0.01,
          "%s: the archived value was used", what);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

#ifdef DARLING
        char logPath[1024];
        snprintf(logPath, sizeof logPath, "%s",
                 [[NSTemporaryDirectory() stringByAppendingPathComponent:@"appkit-color-catalog-XXXXXX"] fileSystemRepresentation]);
        int logFd = mkstemp(logPath);
        CHECK(logFd >= 0, "no temporary file for the log");
        fflush(stderr);
        int savedStderr = dup(STDERR_FILENO);
        dup2(logFd, STDERR_FILENO);
#endif

        // A name the system defines: the live color wins over the archived value.
        NSColor *live = [NSColor controlBackgroundColor];
        NSColor *c = decodeCatalogColor(@"System", @"controlBackgroundColor", 0.3);
        CHECK(c != nil, "color not decoded");
        CHECK([[c catalogNameComponent] isEqual:@"System"] && [[c colorNameComponent] isEqual:@"controlBackgroundColor"], "names not kept");
        CHECK(fabs(gray(c) - gray(live)) < 0.01, "decoded %g, live system color %g (archived fallback 0.3 used)", gray(c), gray(live));

        NSColor *c2 = decodeCatalogColor(@"System", @"textBackgroundColor", 0.3);
        CHECK(fabs(gray(c2) - gray([NSColor textBackgroundColor])) < 0.01, "textBackgroundColor: decoded %g, live %g", gray(c2), gray([NSColor textBackgroundColor]));

        // Decoding does not change what the system color is afterwards.
        CHECK(fabs(gray([NSColor controlBackgroundColor]) - gray(live)) < 0.01, "system color changed by decoding");

        // Colors that the display answers or that a class method adds. systemTealColor first:
        // no class method of it has run in this process.
        NSColor *teal = decodeCatalogColor(@"System", @"systemTealColor", 0.3);
        expectLive(teal, [NSColor systemTealColor], "systemTealColor");
        NSColor *red = decodeCatalogColor(@"System", @"systemRedColor", 0.3);
        expectLive(red, [NSColor systemRedColor], "systemRedColor");
        NSColor *underPage = decodeCatalogColor(@"System", @"underPageBackgroundColor", 0.3);
        expectLive(underPage, [NSColor underPageBackgroundColor], "underPageBackgroundColor");

        // Names the system does not know keep the archived value. Known names and
        // an app's own list come first: they must not use up the one line.
        NSColor *l = decodeCatalogColor(@"VDNoSuchList", @"controlBackgroundColor", 0.3);
        CHECK(l != nil && fabs(gray(l) - 0.3) < 0.02, "unknown list: got %g, want the archived 0.3", l ? gray(l) : -1);
#ifdef DARLING
        CHECK([fallbackLines(logPath) count] == 0, "a known name or an app's list was logged");
#endif

        NSColor *u = decodeCatalogColor(@"System", @"vdNoSuchColor", 0.3);
        CHECK(u != nil && fabs(gray(u) - 0.3) < 0.02, "unknown name: got %g, want the archived 0.3", u ? gray(u) : -1);
        NSColor *u2 = decodeCatalogColor(@"System", @"vdOtherNoSuchColor", 0.4);
        CHECK(u2 != nil && fabs(gray(u2) - 0.4) < 0.02, "second unknown name: got %g, want the archived 0.4", u2 ? gray(u2) : -1);
#ifdef DARLING
        NSArray *lines = fallbackLines(logPath);
        CHECK([lines count] == 1, "%lu lines for two unknown system names, want 1", (unsigned long) [lines count]);
        for (NSString *line in lines) {
            CHECK([line rangeOfString:@"NoSuchColor"].location == NSNotFound, "the line holds the color's name");
        }

        fflush(stderr);
        dup2(savedStderr, STDERR_FILENO);
        close(savedStderr);
        close(logFd);
        unlink(logPath);
#endif

        // Decoding an unknown name leaves it out of the catalog.
        CHECK([[NSColorList colorListNamed:@"System"] colorWithKey:@"vdNoSuchColor"] == nil, "archived color was registered in the System list");
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
