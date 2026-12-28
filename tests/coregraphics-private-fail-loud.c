// CFLAGS: -framework CoreFoundation -framework CoreGraphics
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

// Private functions that stock applications import (ColorSync Utility, QuickTime Player, Xcode and its
// CoreRE). No permitted source documents their arguments or results, so a call prints the name and aborts. Each
// is called in a child with its stderr piped; the pipe is read to EOF, so a long message cannot be cut short.
static int check(const char *name) {
    void (*function)(const void *) = (void (*)(const void *)) dlsym(RTLD_DEFAULT, name);
    if (function == NULL) { printf("FAIL: %s is not exported\n", name); return 1; }
    int fds[2];
    if (pipe(fds) != 0) { printf("FAIL: pipe\n"); return 1; }
    fflush(stdout);
    pid_t child = fork();
    if (child == 0) {
        dup2(fds[1], STDERR_FILENO);
        close(fds[0]); close(fds[1]);
        setrlimit(RLIMIT_CORE, &(struct rlimit){ 0, 0 });
        function(name);
        _exit(0);
    }
    close(fds[1]);
    char message[512] = {0};
    size_t length = 0;
    for (;;) {
        char chunk[128];
        ssize_t got = read(fds[0], chunk, sizeof chunk);
        if (got <= 0) break;
        for (ssize_t i = 0; i < got && length < sizeof message - 1; i++) message[length++] = chunk[i];
    }
    close(fds[0]);
    int status = 0;
    waitpid(child, &status, 0);
    if (!(WIFSIGNALED(status) && WTERMSIG(status) == SIGABRT)) { printf("FAIL: %s did not abort\n", name); return 1; }
    if (strstr(message, name) == NULL) { printf("FAIL: the message of %s does not name it\n", name); return 1; }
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
    int failures = 0;
    for (size_t i = 0; i < sizeof names / sizeof names[0]; i++) failures += check(names[i]);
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
