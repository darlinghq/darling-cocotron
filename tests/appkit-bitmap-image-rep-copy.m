// -[NSBitmapImageRep copy] is an independent object (NSCopying): it has its own reference to the CGImage and the color
// space and its own copy of the pixel data, so releasing the copy and the original in either order releases each
// resource once, and writing to one rep's pixels leaves the other alone. A copy that shares them is a double release
// (use after free) and aliased pixels. Covers a rep that owns its planes, a planar one, one whose planes belong to the
// caller (the copy must not point into the caller's buffer), and one made from a CGImage with and without its
// bitmap data requested yet. Retain counts and pointer identity make the checks deterministic; run it also with
// MallocScribble=1 so a double free shows. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define EXPECT(cond, msg) do { if (!(cond)) { printf("FAIL line %d: %s\n", __LINE__, msg); return 1; } } while (0)

static void fillPattern(unsigned char *bytes, size_t length, unsigned char seed) {
    for (size_t i = 0; i < length; i++)
        bytes[i] = (unsigned char) (seed + i * 7);
}

static NSBitmapImageRep *newRep(unsigned char **planes, BOOL planar, int samples, BOOL alpha, NSString *space) {
    return [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: planes
                                                   pixelsWide: 4
                                                   pixelsHigh: 3
                                                bitsPerSample: 8
                                              samplesPerPixel: samples
                                                     hasAlpha: alpha
                                                     isPlanar: planar
                                               colorSpaceName: space
                                                  bytesPerRow: planar ? 4 : samples * 4
                                                 bitsPerPixel: 0];
}

static void releaseBytes(void *info, const void *data, size_t size) { free(info); }

// A 4x3 RGBA image with its own bytes.
static CGImageRef newImage(void) {
    size_t length = 4 * 3 * 4;
    unsigned char *bytes = malloc(length);
    fillPattern(bytes, length, 11);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGDataProviderRef provider = CGDataProviderCreateWithData(bytes, bytes, length, releaseBytes);
    CGImageRef image = CGImageCreate(4, 3, 8, 32, 16, space, kCGImageAlphaPremultipliedLast, provider, NULL, NO,
                                     kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CGColorSpaceRelease(space);
    return image;
}

static BOOL sameFormat(NSBitmapImageRep *a, NSBitmapImageRep *b) {
    return [a pixelsWide] == [b pixelsWide] && [a pixelsHigh] == [b pixelsHigh] && [a bitsPerSample] == [b bitsPerSample] &&
           [a samplesPerPixel] == [b samplesPerPixel] && [a bitsPerPixel] == [b bitsPerPixel] &&
           [a bytesPerRow] == [b bytesPerRow] && [a isPlanar] == [b isPlanar] && [a hasAlpha] == [b hasAlpha] &&
           [a bitmapFormat] == [b bitmapFormat] && [[a colorSpaceName] isEqualToString: [b colorSpaceName]];
}

// Every plane of the copy is its own buffer with the original's bytes.
static int checkPlanes(NSBitmapImageRep *original, NSBitmapImageRep *copy) {
    unsigned char *a[5], *b[5];
    int count = [original numberOfPlanes];
    size_t length = (size_t) [original bytesPerRow] * [original pixelsHigh];

    [original getBitmapDataPlanes: a];
    [copy getBitmapDataPlanes: b];
    for (int i = 0; i < count; i++) {
        EXPECT(a[i] != NULL && b[i] != NULL, "plane exists");
        EXPECT(a[i] != b[i], "the copy has its own plane buffer");
        EXPECT(memcmp(a[i], b[i], length) == 0, "the copy has the original's pixels");
    }
    return 0;
}

// Writing to the copy leaves the original, and the other way round.
static int checkIndependentPixels(NSBitmapImageRep *original, NSBitmapImageRep *copy) {
    unsigned char before = [original bitmapData][0];

    [copy bitmapData][0] = (unsigned char) (before + 1);
    EXPECT([original bitmapData][0] == before, "writing to the copy changed the original");
    [original bitmapData][1] ^= 0xff;
    EXPECT([copy bitmapData][1] != [original bitmapData][1], "writing to the original changed the copy");
    return 0;
}

// Releases a copy and an original in the given order and touches the survivor afterwards.
static int releaseBoth(NSBitmapImageRep *original, NSBitmapImageRep *copy, BOOL copyFirst) {
    NSBitmapImageRep *first = copyFirst ? copy : original;
    NSBitmapImageRep *second = copyFirst ? original : copy;
    unsigned char saved = [second bitmapData][0];

    [first release];
    EXPECT([second bitmapData][0] == saved, "the survivor reads its pixels");
    // a planar rep cannot make an image (-createCGImageIfNeeded is unimplemented for it)
    if (![second isPlanar]) {
        CGImageRef image = [second CGImage];
        EXPECT(image != NULL && CGImageGetWidth(image) == 4, "the survivor makes its image");
    }
    [second release];
    return 0;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    for (int order = 0; order < 2; order++) {
        BOOL copyFirst = order == 0;

        // owned planes
        NSBitmapImageRep *rep = newRep(NULL, NO, 4, YES, NSDeviceRGBColorSpace);
        fillPattern([rep bitmapData], (size_t) [rep bytesPerRow] * 3, 3);
        NSBitmapImageRep *copy = [rep copy];
        EXPECT(copy != nil && copy != rep && [copy isKindOfClass: [NSBitmapImageRep class]], "copy is a new rep");
        EXPECT(sameFormat(rep, copy), "owned: same format");
        if (checkPlanes(rep, copy) || checkIndependentPixels(rep, copy) || releaseBoth(rep, copy, copyFirst))
            return 1;

        // planar RGB, three planes
        rep = newRep(NULL, YES, 3, NO, NSDeviceRGBColorSpace);
        unsigned char *planes[5];
        [rep getBitmapDataPlanes: planes];
        for (int i = 0; i < 3; i++)
            fillPattern(planes[i], (size_t) [rep bytesPerRow] * 3, (unsigned char) (20 * i));
        copy = [rep copy];
        EXPECT(copy != rep && sameFormat(rep, copy) && [copy isPlanar], "planar: copy and format");
        if (checkPlanes(rep, copy) || checkIndependentPixels(rep, copy) || releaseBoth(rep, copy, copyFirst))
            return 1;

        // planes that belong to the caller: the copy must not point at them
        size_t length = 4 * 3 * 4;
        unsigned char *mine = malloc(length);
        unsigned char *given[1] = { mine };
        fillPattern(mine, length, 5);
        rep = newRep(given, NO, 4, YES, NSDeviceRGBColorSpace);
        EXPECT([rep bitmapData] == mine, "the rep uses the caller's buffer");
        copy = [rep copy];
        EXPECT([copy bitmapData] != mine, "the copy has its own buffer, not the caller's");
        EXPECT(memcmp([copy bitmapData], mine, length) == 0, "caller-owned: same pixels");
        if (releaseBoth(rep, copy, copyFirst))
            return 1;
        free(mine);

        // made from a CGImage: the copy retains the image and the color space
        CGImageRef image = newImage();
        rep = [[NSBitmapImageRep alloc] initWithCGImage: image];
        EXPECT(rep != nil && [rep CGImage] == image, "rep keeps the image");
        NSColorSpace *space = [rep colorSpace];
        EXPECT(space != nil, "rep has a color space");
        CFIndex imageCount = CFGetRetainCount(image);
        NSUInteger spaceCount = [space retainCount];
        copy = [rep copy];
        EXPECT(CFGetRetainCount(image) > imageCount, "the copy retains the CGImage");
        EXPECT([space retainCount] > spaceCount, "the copy retains the color space");
        EXPECT([copy CGImage] == image && [copy colorSpace] == space, "the copy shows the same image and space");
        EXPECT(sameFormat(rep, copy), "image: same format");
        // the bitmap data was not requested yet: each rep makes its own on first use
        EXPECT([copy bitmapData] != NULL && [rep bitmapData] != NULL && [copy bitmapData] != [rep bitmapData],
               "image: the reps have their own bitmap data");
        if (checkPlanes(rep, copy) || checkIndependentPixels(rep, copy))
            return 1;
        EXPECT(CFGetRetainCount(image) >= 3, "both reps and the test hold the image");
        if (releaseBoth(rep, copy, copyFirst))
            return 1;
        EXPECT(CFGetRetainCount(image) == 1, "once both reps are gone only the test holds the image");
        CGImageRelease(image);

        // bitmap data of an image rep that exists before the copy
        image = newImage();
        rep = [[NSBitmapImageRep alloc] initWithCGImage: image];
        unsigned char *loaded = [rep bitmapData];
        EXPECT(loaded != NULL, "image rep bitmap data");
        copy = [rep copy];
        EXPECT([copy bitmapData] != loaded && memcmp([copy bitmapData], loaded, length) == 0,
               "image rep with data: the copy has its own pixels");
        if (releaseBoth(rep, copy, copyFirst))
            return 1;
        CGImageRelease(image);
    }

    [pool drain];
    printf("PASS: NSBitmapImageRep copies own their CGImage, color space and planes\n");
    return 0;
}
