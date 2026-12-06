// The private image provider SPI: CGImageProviderCreate, CGImageCreateWithImageProvider, CGImageBlockCreate and
// CGImageBlockSetCreate, with the names, signatures and callback structs declared in the open-source header
// Source/WebCore/PAL/pal/spi/cg/CoreGraphicsSPI.h of WebKit (BSD-2-clause). A provider whose copyImageBlockSet
// returns a set of two blocks gives an image whose pixels are the blocks placed by their rects, in the layout the
// kCGImageProviderBitmapInfo number of the aux dictionary gives (without it, the colour space's components and no
// alpha); a block's release callback gets the block's info and the block; the provider calls releaseInfo once
// when it is released. The layout without the key, the release callback's arguments and the key's value were
// observed on macOS 26.7.3, where this test passes as well. Pixels are read by drawing the image 1:1 into a bitmap
// context, so the test does not depend on how the image keeps them.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct CGImageProvider *CGImageProviderRef;
typedef struct CGImageBlock *CGImageBlockRef;
typedef struct CGImageBlockSet *CGImageBlockSetRef;

typedef struct {
    unsigned version;
    CGImageBlockSetRef (*copyImageBlockSet)(void *info, CGImageProviderRef provider, CGRect sourceRect,
                                            CGSize destinationSize, CFDictionaryRef options);
    void (*releaseInfo)(void *info);
} CallbacksVersion1;

typedef struct {
    unsigned version;
    CGImageBlockSetRef (*copyImageBlockSet)(void *info, CGImageProviderRef provider, CGRect sourceRect,
                                            CGSize destinationSize, CFDictionaryRef options);
    void *(*copyIOSurface)(void *info, CGImageProviderRef provider, CFDictionaryRef options);
    void (*releaseInfo)(void *info);
} CallbacksVersion2;

typedef struct { unsigned version; void (*release)(void *info, CGImageBlockRef block); } BlockCallbacks;
typedef struct { unsigned version; void (*releaseInfo)(void *info); } BlockSetCallbacks;

extern CGImageProviderRef CGImageProviderCreate(CGSize, int32_t, CGColorSpaceRef, void *info, const void *callbacks,
                                                CFDictionaryRef aux);
extern CGImageRef CGImageCreateWithImageProvider(CGImageProviderRef, const CGFloat *decode, bool interpolate,
                                                 CGColorRenderingIntent);
extern CGImageBlockRef CGImageBlockCreate(const void *data, CGRect, size_t bytesPerRow, void *info,
                                          const BlockCallbacks *);
extern CGImageBlockSetRef CGImageBlockSetCreate(CGImageProviderRef, CGSize, CGRect, size_t count,
                                                const CGImageBlockRef blocks[], void *info, const BlockSetCallbacks *);
extern CGSize CGImageProviderGetSize(CGImageProviderRef);
extern CGImageProviderRef CGImageProviderRetain(CGImageProviderRef);
extern void CGImageProviderRelease(CGImageProviderRef);
extern const CFStringRef kCGImageProviderBitmapInfo;

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { Width = 4, Height = 2 };
static const uint8_t left[2 * 2 * 4] = {   // 2 x 2 pixels BGRA, premultiplied, opaque red
    0, 0, 255, 255, 0, 0, 255, 255,
    0, 0, 255, 255, 0, 0, 255, 255,
};
// The right block has a row pitch of 12 bytes for 8 bytes of pixels: its stride is the block's, not the width's.
static const uint8_t right[2 * 12] = {     // 2 x 2 pixels, opaque green
    0, 255, 0, 255, 0, 255, 0, 255, 9, 9, 9, 9,
    0, 255, 0, 255, 0, 255, 0, 255, 9, 9, 9, 9,
};
// 2 x 2 pixels of three bytes, R G B, in rows of 8 bytes: blue on the left, white on the right.
static const uint8_t rgb24[2 * 8] = {
    0, 0, 255, 255, 255, 255, 7, 7,
    0, 0, 255, 255, 255, 255, 7, 7,
};

static int infoReleases, blockReleases, blockReleaseArgsOK, setReleases, copies;
static CGImageBlockRef madeBlocks[2];
static int blockInfo[2];

static void releaseInfo(void *info) { infoReleases++; }
static void releaseBlock(void *info, CGImageBlockRef block) {
    blockReleases++;
    for (int i = 0; i < 2; i++)
        if (info == &blockInfo[i] && block == madeBlocks[i])
            blockReleaseArgsOK++;
}
static void releaseSet(void *info) { setReleases++; }

static CGImageBlockSetRef copySet(void *info, CGImageProviderRef provider, CGRect source, CGSize destination,
                                  CFDictionaryRef options) {
    copies++;
    BlockCallbacks bc = { 0, releaseBlock };
    BlockSetCallbacks sc = { 0, releaseSet };
    madeBlocks[0] = CGImageBlockCreate(left, CGRectMake(0, 0, 2, 2), 8, &blockInfo[0], &bc);
    madeBlocks[1] = CGImageBlockCreate(right, CGRectMake(2, 0, 2, 2), 12, &blockInfo[1], &bc);
    return CGImageBlockSetCreate(provider, destination, source, 2, madeBlocks, NULL, &sc);
}

static CGImageBlockSetRef copyRGB24(void *info, CGImageProviderRef provider, CGRect source, CGSize destination,
                                    CFDictionaryRef options) {
    CGImageBlockRef blocks[1] = { CGImageBlockCreate(rgb24, CGRectMake(0, 0, 2, 2), 8, NULL, NULL) };
    return CGImageBlockSetCreate(provider, destination, source, 1, blocks, NULL, NULL);
}

// Two rows that differ: the first is blue, the second red (BGRA).
static const uint8_t twoRows[2 * 2 * 4] = {
    255, 0, 0, 255, 255, 0, 0, 255,
    0, 0, 255, 255, 0, 0, 255, 255,
};

// One block that reaches beyond the image on the right and above: only its inside part lands in the image.
static CGImageBlockSetRef copyClipped(void *info, CGImageProviderRef provider, CGRect source, CGSize destination,
                                      CFDictionaryRef options) {
    CGImageBlockRef blocks[1] = { CGImageBlockCreate(twoRows, CGRectMake(3, -1, 2, 2), 8, NULL, NULL) };
    return CGImageBlockSetCreate(provider, destination, source, 1, blocks, NULL, NULL);
}

// Draws image 1:1 into a BGRA premultiplied context of its size and copies out the pixels (4 bytes each, rows top down).
static void drawPixels(CGImageRef image, uint8_t *out, size_t width, size_t height) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    memset(out, 0, width * height * 4);
    CGContextRef ctx = CGBitmapContextCreate(out, width, height, 8, width * 4, rgb,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), image);
    CGContextRelease(ctx);
    CGColorSpaceRelease(rgb);
}

static int isBGRA(const uint8_t *p, int b, int g, int r, int a) {
    return abs(p[0] - b) <= 1 && abs(p[1] - g) <= 1 && abs(p[2] - r) <= 1 && abs(p[3] - a) <= 1;
}

static void checkRedGreen(CGImageRef image) {
    CHECK(image != NULL);
    if (image == NULL)
        return;
    CHECK(CGImageGetWidth(image) == Width && CGImageGetHeight(image) == Height);
    uint8_t pixels[Width * Height * 4];
    drawPixels(image, pixels, Width, Height);
    for (size_t y = 0; y < Height; y++)
        for (size_t x = 0; x < Width; x++) {
            const uint8_t *p = pixels + (y * Width + x) * 4;
            CHECK(x < 2 ? isBGRA(p, 0, 0, 255, 255) : isBGRA(p, 0, 255, 0, 255));
        }
}

static CFDictionaryRef bitmapInfoDictionary(int32_t value) {
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberSInt32Type, &value);
    CFDictionaryRef dictionary = CFDictionaryCreate(NULL, (const void **)&kCGImageProviderBitmapInfo,
                                                    (const void **)&number, 1, &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    CFRelease(number);
    return dictionary;
}

int main(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGSize size = CGSizeMake(Width, Height);
    CFDictionaryRef bgra = bitmapInfoDictionary(kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);

    CHECK(CFStringCompare(kCGImageProviderBitmapInfo, CFSTR("kCGImageProviderBitmapInfo"), 0) == kCFCompareEqualTo);

    CallbacksVersion2 v2 = { 2, copySet, NULL, releaseInfo };
    CGImageProviderRef provider = CGImageProviderCreate(size, 1, rgb, NULL, &v2, bgra);
    CHECK(provider != NULL);
    CHECK(CGImageProviderGetSize(provider).width == Width && CGImageProviderGetSize(provider).height == Height);
    CGImageRef image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    CHECK(image != NULL && CGImageGetBitsPerPixel(image) == 32);
    checkRedGreen(image);
    CHECK(copies >= 1);
    // The block set was released with its blocks; each block's release got its info and the block.
    CHECK(blockReleases == 2 && blockReleaseArgsOK == 2 && setReleases == 1);
    CHECK(infoReleases == 0);
    CGImageRelease(image);
    // Retain and release pair up; the info goes with the last release.
    CHECK(CGImageProviderRetain(provider) == provider);
    CGImageProviderRelease(provider);
    CHECK(infoReleases == 0);
    CGImageProviderRelease(provider);
    CHECK(infoReleases == 1);

    // The version 1 layout (no copyIOSurface) gives the same image.
    CallbacksVersion1 v1 = { 1, copySet, releaseInfo };
    provider = CGImageProviderCreate(size, 1, rgb, NULL, &v1, bgra);
    CHECK(provider != NULL);
    image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    checkRedGreen(image);
    CGImageRelease(image);
    CGImageProviderRelease(provider);
    CHECK(infoReleases == 2);

    // Without kCGImageProviderBitmapInfo, an 8-bit RGB provider's pixels are three bytes, no alpha.
    CallbacksVersion1 plain = { 1, copyRGB24, NULL };
    provider = CGImageProviderCreate(CGSizeMake(2, 2), 1, rgb, NULL, &plain, NULL);
    image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    CHECK(image != NULL);
    if (image != NULL) {
        CHECK(CGImageGetBitsPerPixel(image) == 24 && CGImageGetAlphaInfo(image) == kCGImageAlphaNone);
        uint8_t pixels[2 * 2 * 4];
        drawPixels(image, pixels, 2, 2);
        for (int i = 0; i < 4; i++)
            CHECK(i % 2 == 0 ? isBGRA(pixels + i * 4, 255, 0, 0, 255) : isBGRA(pixels + i * 4, 255, 255, 255, 255));
        CGImageRelease(image);
    }
    CGImageProviderRelease(provider);

    // A block that sticks out is clipped: the image has red at its last column in the first row only (the block's
    // second row is the image's first row), nothing elsewhere.
    CallbacksVersion1 clipped = { 1, copyClipped, NULL };
    provider = CGImageProviderCreate(size, 1, rgb, NULL, &clipped, bgra);
    image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    CHECK(image != NULL);
    if (image != NULL) {
        uint8_t pixels[Width * Height * 4];
        drawPixels(image, pixels, Width, Height);
        for (size_t y = 0; y < Height; y++)
            for (size_t x = 0; x < Width; x++) {
                const uint8_t *p = pixels + (y * Width + x) * 4;
                CHECK(x == 3 && y == 0 ? isBGRA(p, 0, 0, 255, 255) : isBGRA(p, 0, 0, 0, 0));
            }
        CGImageRelease(image);
    }
    CGImageProviderRelease(provider);

    // A block set with a NULL block is refused.
    CGImageBlockRef nullBlock[1] = { NULL };
    CHECK(CGImageBlockSetCreate(NULL, size, CGRectMake(0, 0, 4, 2), 1, nullBlock, NULL, NULL) == NULL);

    // Unusable arguments give NULL.
    CHECK(CGImageProviderCreate(size, 1, rgb, NULL, NULL, NULL) == NULL);
    CHECK(CGImageCreateWithImageProvider(NULL, NULL, false, kCGRenderingIntentDefault) == NULL);

    CFRelease(bgra);
    CGColorSpaceRelease(rgb);
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
