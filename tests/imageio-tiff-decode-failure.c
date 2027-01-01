// A TIFF whose pixels cannot be decoded gives no image through ImageIO, instead of an image of whatever the
// pixel buffer held: strip data that ends early, a compression libtiff does not know, dimensions that are zero,
// negative as an int or too large, a width that the directory parser and libtiff read differently, and a second
// directory that libtiff rejects. A good file still decodes to the stored pixels. The files are built here.
#include <ImageIO/ImageIO.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(cond, msg) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, msg); \
            failures++; \
        } \
    } while (0)

enum { kShort = 3, kLong = 4 };

typedef struct {
    uint32_t width, height, compression;
    uint32_t secondWidthTag; // when not 0, a second ImageWidth entry with this value
    int secondDirectory;     // a further directory without StripOffsets
} Spec;

static const unsigned char kPixels[12] = {10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120};

static size_t put16(unsigned char *out, size_t at, uint32_t value) {
    out[at] = value & 0xff;
    out[at + 1] = (value >> 8) & 0xff;
    return at + 2;
}

static size_t put32(unsigned char *out, size_t at, uint32_t value) {
    at = put16(out, at, value & 0xffff);
    return put16(out, at, value >> 16);
}

static size_t putEntry(unsigned char *out, size_t at, uint32_t tag, uint32_t type, uint32_t count, uint32_t value) {
    at = put16(out, at, tag);
    at = put16(out, at, type);
    at = put32(out, at, count);
    return put32(out, at, value);
}

// A little-endian RGB TIFF: header, the BitsPerSample values, the directories, then 12 bytes of pixels at the end.
static size_t makeTIFF(unsigned char *out, Spec spec) {
    const uint32_t bitsOffset = 8, firstDirectory = 14;
    const uint32_t entries = spec.secondWidthTag != 0 ? 10 : 9;
    const uint32_t firstEnd = firstDirectory + 2 + entries * 12 + 4;
    const uint32_t pixelsOffset = firstEnd + (spec.secondDirectory ? 2 + 7 * 12 + 4 : 0);
    size_t at = 0;

    out[at++] = 'I';
    out[at++] = 'I';
    at = put16(out, at, 42);
    at = put32(out, at, firstDirectory);
    for (int i = 0; i < 3; i++)
        at = put16(out, at, 8);

    at = put16(out, at, entries);
    at = putEntry(out, at, 256, kLong, 1, spec.width);
    if (spec.secondWidthTag != 0)
        at = putEntry(out, at, 256, kLong, 1, spec.secondWidthTag);
    at = putEntry(out, at, 257, kLong, 1, spec.height);
    at = putEntry(out, at, 258, kShort, 3, bitsOffset);
    at = putEntry(out, at, 259, kShort, 1, spec.compression);
    at = putEntry(out, at, 262, kShort, 1, 2);
    at = putEntry(out, at, 273, kLong, 1, pixelsOffset);
    at = putEntry(out, at, 277, kShort, 1, 3);
    at = putEntry(out, at, 278, kLong, 1, spec.height);
    at = putEntry(out, at, 279, kLong, 1, sizeof(kPixels));
    at = put32(out, at, spec.secondDirectory ? firstEnd : 0);

    if (spec.secondDirectory) {
        at = put16(out, at, 7);
        at = putEntry(out, at, 256, kLong, 1, 2);
        at = putEntry(out, at, 257, kLong, 1, 2);
        at = putEntry(out, at, 258, kShort, 3, bitsOffset);
        at = putEntry(out, at, 259, kShort, 1, 1);
        at = putEntry(out, at, 262, kShort, 1, 2);
        at = putEntry(out, at, 277, kShort, 1, 3);
        at = putEntry(out, at, 278, kLong, 1, 2);
        at = put32(out, at, 0);
    }

    memcpy(out + at, kPixels, sizeof(kPixels));
    return at + sizeof(kPixels);
}

// The image at index, made from the file without its last `cut` bytes.
static CGImageRef decode(Spec spec, size_t cut, size_t index) {
    unsigned char bytes[512];
    size_t length = makeTIFF(bytes, spec) - cut;
    CFDataRef data = CFDataCreate(NULL, bytes, (CFIndex) length);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CFRelease(data);
    CHECK(source != NULL, "source");
    if (source == NULL)
        return NULL;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, index, NULL);
    CFRelease(source);
    return image;
}

static void checkRejected(const char *name, Spec spec, size_t cut, size_t index) {
    CGImageRef image = decode(spec, cut, index);
    CHECK(image == NULL, name);
    if (image != NULL)
        CGImageRelease(image);
}

static void checkGood(const char *name, Spec spec) {
    CGImageRef image = decode(spec, 0, 0);
    CHECK(image != NULL, name);
    if (image == NULL)
        return;
    CHECK(CGImageGetWidth(image) == 2 && CGImageGetHeight(image) == 2, name);
    CFDataRef pixels = CGDataProviderCopyData(CGImageGetDataProvider(image));
    size_t rowBytes = CGImageGetBytesPerRow(image), pixelBytes = CGImageGetBitsPerPixel(image) / 8;
    CHECK(pixels != NULL && pixelBytes >= 3 && CFDataGetLength(pixels) >= (CFIndex) (rowBytes + 2 * pixelBytes), name);
    if (pixels != NULL && pixelBytes >= 3 && CFDataGetLength(pixels) >= (CFIndex) (rowBytes + 2 * pixelBytes)) {
        const unsigned char *p = CFDataGetBytePtr(pixels);
        for (size_t y = 0; y < 2; y++)
            for (size_t x = 0; x < 2; x++)
                CHECK(memcmp(p + y * rowBytes + x * pixelBytes, kPixels + (y * 2 + x) * 3, 3) == 0, name);
    }
    if (pixels != NULL)
        CFRelease(pixels);
    CGImageRelease(image);
}

int main(void) {
    const Spec good = {2, 2, 1, 0, 0};
    checkGood("good file", good);

    // Half of the strip is missing. Nothing of a partly decoded image is returned.
    checkRejected("truncated strip", good, 6, 0);
    checkRejected("unknown compression", (Spec){2, 2, 0x7777, 0, 0}, 0, 0);
    checkRejected("zero width", (Spec){0, 2, 1, 0, 0}, 0, 0);
    checkRejected("width that is negative as an int", (Spec){0x80000000u, 2, 1, 0, 0}, 0, 0);
    // 4 * 0x40000001 is 4 in 32 bits.
    checkRejected("row length that overflows", (Spec){0x40000001u, 4, 1, 0, 0}, 0, 0);
    // The directory parser keeps the last ImageWidth, libtiff the first.
    checkRejected("width read two ways", (Spec){2, 2, 1, 1, 0}, 0, 0);

    const Spec twoDirectories = {2, 2, 1, 0, 1};
    checkGood("first of two directories", twoDirectories);
    checkRejected("directory without strips", twoDirectories, 0, 1);

    if (failures == 0)
        puts("PASS undecodable TIFF gives no image, good TIFF decodes");
    return failures != 0;
}
