#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

// Loads the headroom functions with dlsym so a CoreGraphics without them
// prints FAIL instead of failing to launch.
typedef CGColorRef (*CreateFn)(float, CGColorSpaceRef, CGFloat, CGFloat, CGFloat, CGFloat);
typedef float (*GetFn)(CGColorRef);

static int failures;

static void expect(BOOL ok, const char *what)
{
    if (!ok)
    {
        printf("FAIL: %s\n", what);
        failures++;
    }
}

static BOOL near(CGFloat a, CGFloat b)
{
    return fabs(a - b) < 0.00001;
}

static void checkColor(CGColorRef c, CGColorSpaceRef space, const CGFloat *want, float headroom, GetFn get, const char *tag)
{
    char m[96];
    snprintf(m, sizeof m, "%s: color exists", tag);
    expect(c != NULL, m);
    if (c == NULL)
        return;
    snprintf(m, sizeof m, "%s: component count", tag);
    expect(CGColorGetNumberOfComponents(c) == 4, m);
    const CGFloat *got = CGColorGetComponents(c);
    for (int i = 0; i < 4; i++)
    {
        snprintf(m, sizeof m, "%s: component %d", tag, i);
        expect(near(got[i], want[i]), m);
    }
    snprintf(m, sizeof m, "%s: alpha", tag);
    expect(near(CGColorGetAlpha(c), want[3]), m);
    snprintf(m, sizeof m, "%s: color space", tag);
    expect(CFEqual(CGColorGetColorSpace(c), space), m);
    snprintf(m, sizeof m, "%s: headroom", tag);
    expect(get != NULL && get(c) == headroom, m);
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool
    {
        CreateFn create = (CreateFn) dlsym(RTLD_DEFAULT, "CGColorCreateWithContentHeadroom");
        GetFn get = (GetFn) dlsym(RTLD_DEFAULT, "CGColorGetContentHeadroom");
        Dl_info info;
        if (get != NULL && dladdr((void *) get, &info))
            printf("image=%s\n", info.dli_fname);
        else if (dladdr((void *) CGColorGetAlpha, &info))
            printf("image=%s\n", info.dli_fname);
        expect(create != NULL, "CGColorCreateWithContentHeadroom is exported");
        expect(get != NULL, "CGColorGetContentHeadroom is exported");

        CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGColorSpaceRef ext = CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
        const CGFloat a[] = {0.2, 0.4, 0.6, 0.5};
        const CGFloat b[] = {1.5, -0.25, 0.75, 1.0};

        CGColorRef c0 = create ? create(0.0f, srgb, a[0], a[1], a[2], a[3]) : NULL;
        checkColor(c0, srgb, a, 1.0f, get, "sRGB headroom 0");
        CGColorRef c2 = create ? create(2.0f, ext, b[0], b[1], b[2], b[3]) : NULL;
        checkColor(c2, ext, b, 2.0f, get, "extended sRGB headroom 2");
        CGColorRef plain = CGColorCreate(srgb, a);
        checkColor(plain, srgb, a, 1.0f, get, "plain CGColorCreate");

        if (c2 != NULL && get != NULL && create != NULL)
        {
            CGColorRef alpha = CGColorCreateCopyWithAlpha(c2, 0.25);
            expect(alpha != NULL && get(alpha) == 2.0f && near(CGColorGetAlpha(alpha), 0.25), "copy with alpha keeps headroom");
            CGColorRef same = create(2.0f, ext, b[0], b[1], b[2], b[3]);
            expect(same != NULL && CGColorEqualToColor(c2, same), "same headroom equal");
            CGColorRef other = create(4.0f, ext, b[0], b[1], b[2], b[3]);
            expect(other != NULL && !CGColorEqualToColor(c2, other), "different headroom not equal");
            CGColorRef matched = CGColorCreateCopyByMatchingToColorSpace(srgb, kCGRenderingIntentDefault, c2, NULL);
            expect(matched != NULL && get(matched) == 1.0f, "matching to sRGB reports the SDR headroom");
            expect(get(NULL) == 0.0f, "NULL color headroom is 0");

            // macOS 26.7.3: an invalid headroom (NaN, negative, between 0 and 1) gives NULL, and so does a headroom
            // above 1 in a space that is not extended range.
            float bad[] = {0.5f, -1.0f, NAN, INFINITY, 1.5f};
            for (int i = 0; i < 5; i++)
            {
                CGColorRef c = create(bad[i], srgb, a[0], a[1], a[2], a[3]);
                expect(c == NULL, "invalid headroom gives NULL");
                CGColorRelease(c);
            }
            CGColorRef inf = create(INFINITY, ext, b[0], b[1], b[2], b[3]);
            expect(inf != NULL && get(inf) == INFINITY, "extended range accepts infinity");
            CGColorRelease(inf);
            CGColorRef one = create(1.0f, srgb, a[0], a[1], a[2], a[3]);
            expect(one != NULL && get(one) == 1.0f, "sRGB accepts 1");
            CGColorRelease(one);
            CGColorRef unspec = create(0.0f, ext, b[0], b[1], b[2], b[3]);
            expect(unspec != NULL && get(unspec) == 0.0f, "extended range unspecified reads 0");
            CGColorRelease(unspec);
            CGColorSpaceRef gray = CGColorSpaceCreateWithName(kCGColorSpaceGenericGrayGamma2_2);
            CGColorSpaceRef cmyk = CGColorSpaceCreateWithName(kCGColorSpaceGenericCMYK);
            expect(create(2.0f, NULL, a[0], a[1], a[2], a[3]) == NULL, "NULL space gives NULL");
            expect(gray != NULL && create(2.0f, gray, 0, 0, 0, 1) == NULL, "gray space gives NULL");
            expect(cmyk != NULL && create(2.0f, cmyk, 0, 0, 0, 1) == NULL, "CMYK space gives NULL");
            CGColorSpaceRelease(gray);
            CGColorSpaceRelease(cmyk);
            CGColorRelease(alpha);
            CGColorRelease(same);
            CGColorRelease(other);
            CGColorRelease(matched);
        }
        CGColorRelease(c0);
        CGColorRelease(c2);
        CGColorRelease(plain);
        CGColorSpaceRelease(srgb);
        CGColorSpaceRelease(ext);
    }
    printf(failures ? "FAIL: %d checks\n" : "PASS\n", failures);
    return failures ? 1 : 0;
}
