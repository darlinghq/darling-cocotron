// Copyright (C) 2026 Lubos Dolezel
//
// CoreText constants that SwiftUI imports (Font.TextStyle.extraLargeTitle, .extraLargeTitle2 and .caption3, and
// Font.Width.compressed) and that were not exported. The expected values were observed on macOS 26.7.3 (black box): the
// strings of the three text styles, the width -0.3, and the point size, weight and line height of each style (the same
// on every platform at the default content size category).
// Build: clang -framework CoreText -framework Foundation coretext-swiftui-text-style-width-constants.m (no ARC)
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CFStringRef styleValue(const char *symbol) {
    CFStringRef *p = dlsym(RTLD_DEFAULT, symbol);
    return p ? *p : NULL;
}

static BOOL near(CGFloat a, CGFloat b) { return fabs((double)a - (double)b) < 1e-6; }

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    static const struct { const char *symbol; const char *value; CGFloat size, weight, line; } styles[] = {
        { "kCTUIFontTextStyleExtraLargeTitle", "UICTFontTextStyleExtraLargeTitle", 36, 0.4, 42 },
        { "kCTUIFontTextStyleExtraLargeTitle2", "UICTFontTextStyleExtraLargeTitle2", 28, 0.4, 34 },
        { "kCTUIFontTextStyleCaption3", "UICTFontTextStyleCaption3", 10.5, 0.23, 14 },
    };
    CGFloat (*styleSize)(CFStringRef, CFTypeRef, int, CGFloat *, CGFloat *) =
        dlsym(RTLD_DEFAULT, "CTFontDescriptorGetTextStyleSize");
    CTFontDescriptorRef (*withStyle)(CFStringRef, CFStringRef, CFStringRef) =
        dlsym(RTLD_DEFAULT, "CTFontDescriptorCreateWithTextStyle");
    CHECK(styleSize != NULL);
    CHECK(withStyle != NULL);
    for (size_t i = 0; i < sizeof(styles) / sizeof(styles[0]); i++) {
        CFStringRef value = styleValue(styles[i].symbol);
        if (value == NULL || CFGetTypeID(value) != CFStringGetTypeID()) {
            fprintf(stderr, "FAIL %s is missing or not a CFString\n", styles[i].symbol);
            failures++;
            continue;
        }
        NSString *expected = [NSString stringWithUTF8String:styles[i].value];
        if (![(NSString *)value isEqualToString:expected]) {
            fprintf(stderr, "FAIL %s is %s\n", styles[i].symbol, [(NSString *)value UTF8String]);
            failures++;
        }
        if (styleSize == NULL || withStyle == NULL)
            continue;
        // Platform -1 is the default platform, 0 the phone platform, 3 the Mac platform.
        static const int platforms[] = { -1, 0, 3 };
        for (size_t p = 0; p < 3; p++) {
            CGFloat weight = -99, line = -99;
            CGFloat size = styleSize(value, NULL, platforms[p], &weight, &line);
            if (!near(size, styles[i].size) || !near(weight, styles[i].weight) || !near(line, styles[i].line)) {
                fprintf(stderr, "FAIL %s platform %d: size %g weight %g line %g\n", styles[i].symbol, platforms[p],
                        (double)size, (double)weight, (double)line);
                failures++;
            }
        }
        CTFontDescriptorRef descriptor = withStyle(value, NULL, NULL);
        CHECK(descriptor != NULL);
        if (descriptor != NULL) {
            CFNumberRef size = CTFontDescriptorCopyAttribute(descriptor, kCTFontSizeAttribute);
            double points = 0;
            CHECK(size != NULL);
            if (size != NULL) {
                CFNumberGetValue(size, kCFNumberDoubleType, &points);
                CHECK(near(points, styles[i].size));
                CFRelease(size);
            }
            CFRelease(descriptor);
        }
    }

    CGFloat *extraCompressed = dlsym(RTLD_DEFAULT, "kCTFontWidthExtraCompressed");
    CGFloat *compressed = dlsym(RTLD_DEFAULT, "kCTFontWidthCompressed");
    CGFloat *extraCondensed = dlsym(RTLD_DEFAULT, "kCTFontWidthExtraCondensed");
    CHECK(extraCompressed != NULL && compressed != NULL && extraCondensed != NULL);
    if (extraCompressed != NULL && compressed != NULL && extraCondensed != NULL) {
        CHECK(near(*compressed, -0.3));
        CHECK(*extraCompressed < *compressed);
        CHECK(near(*compressed, *extraCondensed));
    }

    [pool drain];
    if (failures == 0)
        printf("CoreText text style and width constants passed\n");
    return failures ? 1 : 0;
}
