// The private image provider SPI: CGImageProviderCreate, CGImageCreateWithImageProvider, CGImageBlockCreate and
// CGImageBlockSetCreate, with the names, signatures and callback structs declared in the open-source header
// Source/WebCore/PAL/pal/spi/cg/CoreGraphicsSPI.h of WebKit (BSD-2-clause). The behaviour is inferred from the
// names and declarations (inference tier: names and declarations only), so the test pins our contract: a provider
// whose copyImageBlockSet returns a set of two blocks gives an image whose pixels are the blocks placed by their
// rects, the provider calls releaseInfo once when it is released, and a block set releases its blocks and its info.
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

typedef void *CGImageProviderRef;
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

typedef struct { unsigned version; void (*release)(void *info); } BlockCallbacks;
typedef struct { unsigned version; void (*releaseInfo)(void *info); } BlockSetCallbacks;

extern CGImageProviderRef CGImageProviderCreate(CGSize, uint32_t, CGColorSpaceRef, void *info, const void *callbacks,
                                                CFDictionaryRef aux);
extern CGImageRef CGImageCreateWithImageProvider(CGImageProviderRef, const CGFloat *decode, bool interpolate,
                                                 CGColorRenderingIntent);
extern CGImageBlockRef CGImageBlockCreate(const void *data, CGRect, size_t bytesPerRow, void *info,
                                          const BlockCallbacks *);
extern CGImageBlockSetRef CGImageBlockSetCreate(CGImageProviderRef, CGSize, CGRect, size_t count,
                                                const CGImageBlockRef blocks[], void *info, const BlockSetCallbacks *);
extern void CGImageBlockSetRelease(CGImageBlockSetRef);
extern CGSize CGImageProviderGetSize(CGImageProviderRef);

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

static int infoReleases, blockReleases, setReleases, copies;

static void releaseInfo(void *info) { infoReleases++; }
static void releaseBlock(void *info) { blockReleases++; }
static void releaseSet(void *info) { setReleases++; }

static CGImageBlockSetRef copySet(void *info, CGImageProviderRef provider, CGRect source, CGSize destination,
                                  CFDictionaryRef options) {
    copies++;
    BlockCallbacks bc = { 0, releaseBlock };
    BlockSetCallbacks sc = { 0, releaseSet };
    CGImageBlockRef blocks[2] = {
        CGImageBlockCreate(left, CGRectMake(0, 0, 2, 2), 8, NULL, &bc),
        CGImageBlockCreate(right, CGRectMake(2, 0, 2, 2), 12, NULL, &bc),
    };
    return CGImageBlockSetCreate(provider, destination, source, 2, blocks, NULL, &sc);
}

// Two rows that differ: the first is blue, the second red.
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

static void checkImage(CGImageRef image) {
    CHECK(image != NULL);
    if (image == NULL)
        return;
    CHECK(CGImageGetWidth(image) == Width && CGImageGetHeight(image) == Height);
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    CHECK(data != NULL);
    if (data != NULL) {
        size_t stride = CGImageGetBytesPerRow(image);
        const uint8_t *bytes = CFDataGetBytePtr(data);
        for (size_t y = 0; y < Height; y++) {
            for (size_t x = 0; x < Width; x++) {
                const uint8_t *p = bytes + y * stride + x * 4;
                CHECK(x < 2 ? (p[0] == 0 && p[1] == 0 && p[2] == 255 && p[3] == 255)
                            : (p[0] == 0 && p[1] == 255 && p[2] == 0 && p[3] == 255));
            }
        }
        CFRelease(data);
    }
}

int main(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGSize size = CGSizeMake(Width, Height);

    CallbacksVersion2 v2 = { 2, copySet, NULL, releaseInfo };
    CGImageProviderRef provider = CGImageProviderCreate(size, 1, rgb, NULL, &v2, NULL);
    CHECK(provider != NULL);
    CHECK(CGImageProviderGetSize(provider).width == Width && CGImageProviderGetSize(provider).height == Height);
    CGImageRef image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    checkImage(image);
    CHECK(copies == 1);
    // The block set was released with its blocks, and the provider's info is not released before the provider.
    CHECK(blockReleases == 2 && setReleases == 1);
    CHECK(infoReleases == 0);
    CGImageRelease(image);
    CFRelease(provider);
    CHECK(infoReleases == 1);

    // The version 1 layout (no copyIOSurface) gives the same image.
    CallbacksVersion1 v1 = { 1, copySet, releaseInfo };
    provider = CGImageProviderCreate(size, 1, rgb, NULL, &v1, NULL);
    CHECK(provider != NULL);
    image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    checkImage(image);
    CGImageRelease(image);
    CFRelease(provider);
    CHECK(infoReleases == 2);

    // A block that sticks out is clipped: the image has red at its last column in the first row only (the block's
    // second row is the image's first row), nothing elsewhere.
    CallbacksVersion1 clipped = { 1, copyClipped, NULL };
    provider = CGImageProviderCreate(size, 1, rgb, NULL, &clipped, NULL);
    image = CGImageCreateWithImageProvider(provider, NULL, false, kCGRenderingIntentDefault);
    CHECK(image != NULL);
    if (image != NULL) {
        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
        CHECK(data != NULL);
        if (data != NULL) {
            const uint8_t *bytes = CFDataGetBytePtr(data);
            size_t stride = CGImageGetBytesPerRow(image);
            // Image row 0 is the block's second row (red), not its first (blue).
            CHECK(bytes[3 * 4 + 0] == 0 && bytes[3 * 4 + 2] == 255 && bytes[3 * 4 + 3] == 255);
            CHECK(bytes[2] == 0 && bytes[stride + 3 * 4 + 3] == 0);
            CFRelease(data);
        }
        CGImageRelease(image);
    }
    CFRelease(provider);

    // A block set with a NULL block is refused.
    CGImageBlockRef nullBlock[1] = { NULL };
    CHECK(CGImageBlockSetCreate(NULL, size, CGRectMake(0, 0, 4, 2), 1, nullBlock, NULL, NULL) == NULL);

    // Unusable arguments give NULL.
    CHECK(CGImageProviderCreate(size, 1, rgb, NULL, NULL, NULL) == NULL);
    CHECK(CGImageCreateWithImageProvider(NULL, NULL, false, kCGRenderingIntentDefault) == NULL);

    CGColorSpaceRelease(rgb);
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
