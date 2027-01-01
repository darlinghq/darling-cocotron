// Copyright (C) 2026 Lubos Dolezel
//
// Private CGImage accessors SwiftUICore imports (names only; signatures are guesses, see CGImage.m):
// CGImageGetIdentifier/GetMask/GetMaskingColors/GetMatte/GetProperty/SetProperty/IsSubimage/CopyHeadroomFromOriginal.
// All eight must resolve to Darling's CoreGraphics, not the macOS cache's.
// Build: clang -framework CoreGraphics -framework Foundation coregraphics-cgimage-private-accessors.m (no ARC)
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static CGImageRef makeImage(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 8, 8, 8, 0, rgb, kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(rgb);
    return image;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    static const char *names[] = {"CGImageGetIdentifier", "CGImageGetMask", "CGImageGetMaskingColors", "CGImageGetMatte",
                                  "CGImageGetProperty", "CGImageSetProperty", "CGImageIsSubimage",
                                  "CGImageCopyHeadroomFromOriginal"};
    void *fn[8];
    Dl_info own;
    CHECK(dladdr((void *)CGImageGetWidth, &own) && own.dli_fname != NULL);
    for (int i = 0; i < 8; i++) {
        fn[i] = dlsym(RTLD_DEFAULT, names[i]);
        Dl_info info;
        bool ok = fn[i] != NULL && dladdr(fn[i], &info) && info.dli_fname != NULL &&
                  strstr(info.dli_fname, "CoreGraphics") != NULL && strcmp(info.dli_fname, own.dli_fname) == 0;
        if (!ok) { fprintf(stderr, "FAIL %s does not resolve to the CoreGraphics of CGImageGetWidth\n", names[i]); failures++; }
    }
    if (failures) { printf("FAIL\n"); return 1; }

    uint64_t (*getId)(CGImageRef) = fn[0];
    CGImageRef (*getMask)(CGImageRef) = fn[1];
    const CGFloat *(*getColors)(CGImageRef) = fn[2];
    CGImageRef (*getMatte)(CGImageRef) = fn[3];
    CFTypeRef (*getProp)(CGImageRef, CFStringRef) = fn[4];
    void (*setProp)(CGImageRef, CFStringRef, CFTypeRef) = fn[5];
    bool (*isSub)(CGImageRef) = fn[6];
    CGImageRef (*copyHeadroom)(CGImageRef, CGImageRef) = fn[7];

    CGImageRef a = makeImage(), b = makeImage();
    uint64_t ia = getId(a), ib = getId(b);
    CHECK(ia != 0 && ib != 0 && ia != ib);
    CHECK(getId(a) == ia);
    CHECK(getId(NULL) == 0);

    CHECK(getMask(a) == NULL);
    CGImageRef masked = CGImageCreateWithMask(a, a);
    CHECK(masked == NULL || getMask(masked) != NULL);
    CHECK(getColors(a) == NULL);
    CHECK(getMatte(a) == NULL);

    CHECK(getProp(a, CFSTR("k")) == NULL);
    setProp(a, CFSTR("k"), CFSTR("v"));
    CHECK(getProp(a, CFSTR("k")) != NULL && CFEqual(getProp(a, CFSTR("k")), CFSTR("v")));
    CHECK(getProp(b, CFSTR("k")) == NULL);
    setProp(a, CFSTR("k"), NULL);
    CHECK(getProp(a, CFSTR("k")) == NULL);
    CHECK(getProp(NULL, CFSTR("k")) == NULL);

    CHECK(isSub(a) == false);
    CGImageRef sub = CGImageCreateWithImageInRect(a, CGRectMake(1, 1, 4, 4));
    CHECK(sub != NULL && isSub(sub) == true);
    CHECK(sub != NULL && getId(sub) != ia);
    CHECK(isSub(NULL) == false);

    CGImageRef hc = copyHeadroom(a, b);
    CHECK(hc != NULL && hc == a);
    CGImageRelease(hc);
    CHECK(copyHeadroom(NULL, b) == NULL);

    CGImageRelease(sub);
    CGImageRelease(masked);
    CGImageRelease(a);
    CGImageRelease(b);
    [pool release];
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
