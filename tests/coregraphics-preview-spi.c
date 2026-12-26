// CFLAGS: -framework CoreGraphics -framework CoreFoundation
// The CoreGraphics names Preview needs that are not public, and kCGPDFContextAccessPermissions. What they answer is
// Darling's own, not recorded on macOS.
#include <CoreGraphics/CoreGraphics.h>
#include <CoreGraphics/CGSDisplaySPI.h>
#include <CoreGraphics/CGStylePrivate.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            printf("FAIL line %d: %s\n", __LINE__, #cond);                     \
            failures++;                                                        \
        }                                                                      \
    } while (0)

int main(void) {
    CHECK(CGSSetDisplayAcceleratorBoost() == kCGErrorSuccess);

    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB(), gray = CGColorSpaceCreateDeviceGray();
    CGColorSpaceRef pattern = CGColorSpaceCreatePattern(NULL);
    CHECK(CGColorSpaceIsICCCompatible(rgb));
    CHECK(CGColorSpaceIsICCCompatible(gray));
    CHECK(!CGColorSpaceIsICCCompatible(pattern));
    CHECK(!CGColorSpaceIsICCCompatible(NULL));

    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithCFData(data);
    CHECK(CGDataConsumerPutBytes(consumer, "abc", 3) == 3);
    CHECK(CGDataConsumerPutBytes(consumer, "de", 2) == 2);
    CHECK(CFDataGetLength(data) == 5 && memcmp(CFDataGetBytePtr(data), "abcde", 5) == 0);
    CHECK(CGDataConsumerPutBytes(NULL, "abc", 3) == 0);
    CGDataConsumerRelease(consumer);
    CFRelease(data);

    CGContextSetLineWidthThreshold(NULL, 1);
    CGFontCacheReset();
    CHECK(CGFontCacheGetLocalCache() == NULL);

    CGFocusRingStyle ring = {0, kCGFocusRingTintBlue, kCGFocusRingOrderingAbove, 1, 3, 0, CGRectZero, 0};
    CGStyleRef style = CGStyleCreateFocusRing(&ring);
    CHECK(style != NULL && CGStyleGetType(style) == kCGStyleFocusRing);
    CHECK(style != NULL && CGStyleGetColor(style) != NULL);
    CGStyleRelease(style);
    CHECK(CGStyleCreateFocusRing(NULL) == NULL);

    CHECK(CFEqual(kCGPDFContextAccessPermissions, CFSTR("kCGPDFContextAccessPermissions")));

    CGColorSpaceRelease(rgb);
    CGColorSpaceRelease(gray);
    CGColorSpaceRelease(pattern);
    if (failures)
        return 1;
    printf("PASS: CoreGraphics names of Preview\n");
    return 0;
}
