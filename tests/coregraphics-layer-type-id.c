// CGLayerGetTypeID: a layer has a type of its own, as on macOS 26.7.3.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>

static int failures;

static void check(int ok, const char *name) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", name);
    failures += !ok;
}

int main(void) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 8, 8, 8, 0, space, kCGImageAlphaPremultipliedLast);
    CGLayerRef layer = CGLayerCreateWithContext(context, CGSizeMake(4, 5), NULL);
    CGImageRef image = CGBitmapContextCreateImage(context);

    check(layer != NULL && CFGetTypeID(layer) == CGLayerGetTypeID(), "a layer has the type");
    check(image != NULL && CFGetTypeID(image) != CGLayerGetTypeID(), "an image does not");
    check(CGLayerGetTypeID() != CGContextGetTypeID() && CGLayerGetTypeID() != CGColorSpaceGetTypeID(), "it is a separate type");

    CGImageRelease(image);
    CGLayerRelease(layer);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return failures != 0;
}
