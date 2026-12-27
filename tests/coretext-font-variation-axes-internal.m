/* Copyright (C) 2026 Lubos Dolezel */
// CTFontCopyVariationAxesInternal is a CoreText function that macOS exports and the SDK does not declare. It gives the
// axes of CTFontCopyVariationAxes, but with the names as the font has them instead of localized ones. Observed on macOS
// 26.7.3; run with -AppleLanguages '(de)' to see the names differ there.
// Usage: coretext-font-variation-axes-internal [variable font file]; the default is a variable font of macOS.
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSArray *withoutNames(NSArray *axes)
{
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *axis in axes) {
        NSMutableDictionary *copy = [[axis mutableCopy] autorelease];
        [copy removeObjectForKey: (id) kCTFontVariationAxisNameKey];
        [result addObject: copy];
    }
    return result;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        CFArrayRef (*copyAxes)(CTFontRef) = dlsym(RTLD_DEFAULT, "CTFontCopyVariationAxesInternal");
        expect(copyAxes != NULL, "the function is exported");
        if (copyAxes == NULL)
            return 1;

        expect(copyAxes(NULL) == NULL, "a NULL font gives NULL");
        CTFontRef plain = CTFontCreateWithName(CFSTR("Helvetica"), 12, NULL);
        expect(CTFontCopyVariationAxes(plain) == NULL && copyAxes(plain) == NULL, "a font without variations gives NULL");
        CFRelease(plain);

        const char *path = argc > 1 && argv[1][0] == '/' ? argv[1] : "/System/Library/Fonts/Supplemental/Skia.ttf";
        NSData *data = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: path]];
        CTFontDescriptorRef descriptor =
                data != nil ? CTFontManagerCreateFontDescriptorFromData((CFDataRef) data) : NULL;
        if (descriptor == NULL) {
            printf("SKIP no variable font at %s\n", path);
        } else {
            CTFontRef font = CTFontCreateWithFontDescriptor(descriptor, 12, NULL);
            NSArray *axes = [(NSArray *) copyAxes(font) autorelease];
            NSArray *publicAxes = [(NSArray *) CTFontCopyVariationAxes(font) autorelease];
            expect([axes count] > 0, "a variable font lists its axes");
            expect([withoutNames(axes) isEqual: withoutNames(publicAxes)], "the axes are those of the public function");
            expect([axes[0][(id) kCTFontVariationAxisNameKey] isEqual: @"Weight"], "the name is the one in the font");

            CFIndex before = CFGetRetainCount((CFArrayRef) axes);
            CFArrayRef again = copyAxes(font);
            expect(again != (CFArrayRef) axes || CFGetRetainCount(again) == before + 1, "the caller owns the result");
            CFRelease(again);
            CFRelease(font);
            CFRelease(descriptor);
        }
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
