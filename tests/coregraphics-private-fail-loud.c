// CFLAGS: -framework CoreFoundation -framework CoreGraphics
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Private functions that stock applications import (ColorSync Utility, QuickTime Player, Xcode and its
// CoreRE). No permitted source documents their arguments or results, so a call prints the name and aborts. The
// abort is caught here: one process for each of the names takes over a minute in Darling.
static sigjmp_buf aborted;
static int messages;

static void caught(int number) {
    (void) number;
    siglongjmp(aborted, 1);
}

static int check(const char *name) {
    void (*function)(const void *) = (void (*)(const void *)) dlsym(RTLD_DEFAULT, name);
    if (function == NULL) { printf("FAIL: %s is not exported\n", name); return 1; }
    if (sigsetjmp(aborted, 1) == 0) {
        function(name);
        printf("FAIL: %s did not abort\n", name);
        return 1;
    }
    char message[512] = {0};
    if (read(messages, message, sizeof message - 1) <= 0 || strstr(message, name) == NULL) {
        printf("FAIL: the message of %s does not name it\n", name);
        return 1;
    }
    return 0;
}

int main(void) {
    static const char *names[] = { "CGBitmapContextCreateWithDictionary", "CGSCopySpaces", "CGSDisableUpdateToken", "CGSReenableUpdateToken", "CGPSContextCreate", "CGPSConverterConvertFromURLToURL",
        "CGColorConversionInfoIterateFunctionsWithCallbacks", "CGColorMatrixGetMatrix",
        "CGColorTRCGetFunction", "CGColorTRCGetGammaID",
        "CGColorTransformConvertData", "CGImageGetImageProvider",
        "CGImageProviderCopyIOSurface",
        "CGClipGetMask", "CGClipGetMode", "CGClipGetPath", "CGClipGetRect", "CGClipGetTextClipping",
        "CGClipGetType", "CGClipMaskGetBounds", "CGClipMaskGetImage", "CGClipMaskGetMatrix", "CGClipMaskGetRect",
        "CGClipStackCreateMutableCopy", "CGClipStackGetClipAtIndex", "CGClipStackGetCount",
        "CGClipStackGetIdentifier", "CGClipStackGetRect", "CGClipStackRelease", "CGColorCurveGetGamma",
        "CGColorCurveRelease", "CGColorSpaceCreateConversionCurve", "CGColorSpaceGetAlternateColorSpace",
        "CGContextClear", "CGContextDrawPatternCell", "CGContextSetStrokeAdjust", "CGDashGetPattern",
        "CGFontCreateGlyphPath", "CGFontGetIdentifier", "CGFunctionEvaluate", "CGFunctionIsIdentity",
        "CGGradientApplyWithBlock", "CGGradientGetColorSpace", "CGGradientGetLocationCount",
        "CGGradientUsesPremultipliedInterpolation", "CGGStateGetLineWidthThreshold", "CGImageBlockGetBytesPerRow",
        "CGImageBlockGetData", "CGImageBlockGetRect", "CGImageBlockSetGetColorSpace",
        "CGImageBlockSetGetComponentType", "CGImageBlockSetGetCount", "CGImageBlockSetGetImageBlock",
        "CGImageBlockSetGetPixelSize", "CGImageBlockSetGetSize", "CGImageNotificationCenter",
        "CGImageProviderCopyImageBlockSetWithOptions", "CGImageProviderGetBitmapInfo", "CGMetalContextCreate",
        "CGNotificationCenterAddCallback", "CGNotificationCenterRemoveCallback", "CGPathCreateEncodedData",
        "CGPathCreateWithData", "CGPatternGetShading", "CGPatternGetStep", "CGPatternGetType",
        "CGRegionCreateUnionWithRegion", "CGRegionEnumeratorCreate", "CGRegionEnumeratorGetNextRect",
        "CGRegionEnumeratorRelease", "CGRegionIsEmpty", "CGRegionIsValid", "CGRegionRetain", "CGSoftMaskCreate",
        "CGSoftMaskDelegateDrawSoftMask", "CGSoftMaskGetBackground", "CGSoftMaskGetBounds",
        "CGSoftMaskGetIdentifier", "CGSoftMaskGetMatrix", "CGSoftMaskGetTransfer", "CGSoftMaskRelease",
        "CGStyleCreateShadowWithColor", "CGTextClippingCreatePath", "shape_alloc_bounds", "shape_bounds",
        "shape_copy", "shape_count", "shape_empty", "shape_enum_alloc", "shape_enum_free", "shape_enum_next",
        "shape_free", "shape_is_empty", "shape_union" };
    int fds[2];
    if (pipe(fds) != 0 || dup2(fds[1], STDERR_FILENO) < 0 || fcntl(fds[0], F_SETFL, O_NONBLOCK) != 0) {
        printf("FAIL: pipe\n");
        return 1;
    }
    messages = fds[0];
    signal(SIGABRT, caught);
    int failures = 0;
    for (size_t i = 0; i < sizeof names / sizeof names[0]; i++) failures += check(names[i]);
    signal(SIGABRT, SIG_DFL);
    static const char *releases[] = { "CGClipStackRelease", "CGColorCurveRelease", "CGRegionEnumeratorRelease",
        "CGSoftMaskRelease", "shape_free", "shape_enum_free" };
    for (size_t i = 0; i < sizeof releases / sizeof releases[0]; i++) {
        void (*release)(const void *) = (void (*)(const void *)) dlsym(RTLD_DEFAULT, releases[i]);
        if (release != NULL) release(NULL); // An abort here fails the test.
    }
    const CFStringRef *notification = dlsym(RTLD_DEFAULT, "kCGImageWillDeallocate");
    if (notification == NULL || !CFEqual(*notification, CFSTR("kCGImageWillDeallocate"))) {
        printf("FAIL: kCGImageWillDeallocate is missing or has another value\n");
        failures++;
    }
    if (failures == 0) printf("PASS: the private CoreGraphics names fail loudly\n");
    return failures ? 1 : 0;
}
