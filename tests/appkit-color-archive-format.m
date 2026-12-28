// Copyright (C) 2026 Lubos Dolezel
// CFLAGS: -framework Foundation -framework AppKit
//
// The component strings in a keyed archive of an NSColor, as observed with our own programs on macOS 10.14.4 and
// 26.7.3: up to ten significant digits, the alpha only when it is not 1, a terminating NUL. Archives that hold the
// "%f" form that Darling wrote before still load.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL condition, const char *name)
{
    printf("%s %s\n", condition ? "PASS" : "FAIL", name);
    if (!condition)
        failures++;
}

@interface ComponentArchive : NSObject {
@public
    NSInteger space;
    NSString *key;
    const char *text;
    BOOL terminated;
}
@end

@implementation ComponentArchive
- (void) encodeWithCoder: (NSCoder *) coder {
    [coder encodeInt: (int) space forKey: @"NSColorSpace"];
    [coder encodeBytes: (const uint8_t *) text length: strlen(text) + (terminated ? 1 : 0) forKey: key];
}
@end

static NSColor *decode(NSInteger space, NSString *key, const char *text, BOOL terminated)
{
    ComponentArchive *source = [[[ComponentArchive alloc] init] autorelease];
    source->space = space;
    source->key = key;
    source->text = text;
    source->terminated = terminated;

    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *coder = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [coder setClassName: @"NSColor" forClass: [ComponentArchive class]];
    [coder encodeObject: source forKey: @"root"];
    [coder finishEncoding];
    return [NSKeyedUnarchiver unarchiveObjectWithData: data];
}

// The archived component string with its NUL, or nil
static NSString *written(NSColor *color, NSString *key)
{
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: color];
    NSDictionary *archive = [NSPropertyListSerialization propertyListWithData: data options: 0 format: NULL error: NULL];
    NSData *bytes = [[[archive objectForKey: @"$objects"] objectAtIndex: 1] objectForKey: key];
    if ([bytes length] == 0 || ((const char *) [bytes bytes])[[bytes length] - 1] != 0)
        return nil;
    return [NSString stringWithUTF8String: [bytes bytes]];
}

static BOOL near(CGFloat a, CGFloat b)
{
    return fabs(a - b) < 1e-5;
}

int main(void)
{
    @autoreleasepool {
        static const struct {
            const char *name, *key, *text;
        } cases[] = {
            {"calibrated RGB", "NSRGB", "0 0 1"},
            {"calibrated RGB with alpha", "NSRGB", "1 0 0 0.25"},
            {"calibrated RGB, third", "NSRGB", "0.5 0.25 0.125"},
            {"device RGB", "NSRGB", "0.25 0.5 0.75 0.5"},
            {"calibrated white", "NSWhite", "0.5"},
            {"device white with alpha", "NSWhite", "0 0.5"},
            {"CMYK", "NSCMYK", "0.125 0.25 0.375 0.5"},
            {"CMYK with alpha", "NSCMYK", "0 1 0.25 0 0.5"},
        };
        NSColor *colors[] = {
            [NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1],
            [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: .25],
            [NSColor colorWithCalibratedRed: .5 green: .25 blue: .125 alpha: 1],
            [NSColor colorWithDeviceRed: .25 green: .5 blue: .75 alpha: .5],
            [NSColor colorWithCalibratedWhite: .5 alpha: 1],
            [NSColor colorWithDeviceWhite: 0 alpha: .5],
            [NSColor colorWithDeviceCyan: .125 magenta: .25 yellow: .375 black: .5 alpha: 1],
            [NSColor colorWithDeviceCyan: 0 magenta: 1 yellow: .25 black: 0 alpha: .5],
        };
        for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
            NSString *key = [NSString stringWithUTF8String: cases[i].key];
            NSString *text = written(colors[i], key);
            if (![text isEqual: [NSString stringWithUTF8String: cases[i].text]])
                printf("  wrote '%s'\n", [text UTF8String]);
            expect([text isEqual: [NSString stringWithUTF8String: cases[i].text]], cases[i].name);
            NSColor *back = [NSKeyedUnarchiver unarchiveObjectWithData:
                                     [NSKeyedArchiver archivedDataWithRootObject: colors[i]]];
            expect([back isEqual: colors[i]], "  and reads it back");
        }

        NSColor *rgb = decode(1, @"NSRGB", "1.000000 0.500000 0.000000 0.250000", NO);
        expect(near([rgb redComponent], 1) && near([rgb greenComponent], .5) && near([rgb blueComponent], 0) &&
               near([rgb alphaComponent], .25), "old RGB form loads");
        NSColor *white = decode(3, @"NSWhite", "0.500000 1.000000", NO);
        expect(near([white whiteComponent], .5) && near([white alphaComponent], 1), "old white form loads");
        NSColor *cmyk = decode(5, @"NSCMYK", "0.125000 0.250000 0.375000 0.500000 0.750000", NO);
        expect(near([cmyk cyanComponent], .125) && near([cmyk blackComponent], .5) && near([cmyk alphaComponent], .75),
               "old CMYK form loads");
        NSColor *opaque = decode(2, @"NSRGB", "0 1 0", YES);
        expect(near([opaque greenComponent], 1) && near([opaque alphaComponent], 1), "no alpha means opaque");
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
