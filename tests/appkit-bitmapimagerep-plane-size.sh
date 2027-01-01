#!/usr/bin/env bash
# NSBitmapImageRep sizes its pixel plane in size_t: a plane of 2 GiB or more is asked for at its full length or
# refused with NSMallocException, never at a length that wrapped in int arithmetic. -createBitmapIfNeeded,
# -_allocateOwnedPlanes and -createCGImageIfNeeded are cut out of NSBitmapImageRep.m and compiled on the host as C,
# against an allocator that records what it is asked for and gives out nothing over 1 MiB. -initWithCGImage: refuses
# geometry that its int ivars cannot hold, and rows too short for their pixels; it, the end of -initWithData: and
# -[NSImage initWithCGImage:size:] are run the same way. The copy of an image's pixels stays inside both the plane and the provider's data, which may be short
# or missing.
# Usage: tests/appkit-bitmapimagerep-plane-size.sh [NSBitmapImageRep.m [NSImage.m]]
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
source=${1:-$root/AppKit/NSBitmapImageRep.m}
image_source=${2:-$root/AppKit/NSImage.m}

awk '/^static .*(isSampleByteOrder|samplesNeedSwap|swapSamples)\(/ { on = 1 } on { print } on && /^}/ { on = 0 }' "$source" >"$temp/helpers.inc"
for method in _allocateOwnedPlanes createBitmapIfNeeded createCGImageIfNeeded; do
    awk -v m="$method" '$0 ~ "^- \\([A-Za-z]+\\) " m " \\{" { on = 1; found = 1 } on { print } on && /^}/ { on = 0 }
        END { exit !found }' "$source" || { echo "FAIL: no -$method in $source" >&2; exit 1; }
done | sed -E \
    -e 's/^- \(([A-Za-z]+)\) ([A-Za-z_]+) \{/static \1 \2(Rep *self) {/' \
    -e 's/\[self _allocateOwnedPlanes\]/_allocateOwnedPlanes(self)/g' \
    -e 's/\[self numberOfPlanes\]/1/g' \
    -e 's/\[self (_createCGImageFromOneBitPlanes|CGColorSpace|CGBitmapInfo)\]/0/g' \
    -e '/\[NSException raise:/,/\];$/c\RAISE();' >"$temp/methods.inc"

{
    awk '/^static int64_t bytesForRow\(/ { on = 1 } on { print } on && /^}/ { exit }' "$source"
    echo 'static Rep *initWithCGImage(Rep *self, CGImageRef cgImage) {'
    awk '/^- initWithCGImage: \(CGImageRef\) cgImage \{/ { on = 1; next } on { print } on && /^}/ { exit }' "$source" |
        sed -E -e 's/\[NSBitmapImageRep _colorSpaceNameForCGColorSpace: colorSpace\]/0/' -e 's/\[self release\]/release(self)/'
    echo 'static Rep *initWithData(Rep *self, CGImageRef cgImage) {'
    awk '/\[self initWithCGImage: cgImage\]/ { on = 1; found = 1 } on && /if \(xres/ { exit } on { print }
        END { exit !found }' "$source" | sed -E -e 's/\[self initWithCGImage: cgImage\]/initWithCGImage(self, cgImage)/'
    printf 'return self;\n}\n'
    echo 'static Rep *imageInitWithCGImage(Rep *self, CGImageRef cgImage) {'
    awk '/^- initWithCGImage: \(CGImageRef\) cgImage size:/ { on = 1; next } on { print } on && /^}/ { exit }' "$image_source" |
        sed -E -e 's/\[self initWithSize: size\]/self/' -e '/\[\[\[NSBitmapImageRep alloc\]$/{N;s/.*/Rep *rep = newRep(cgImage);/;}' \
            -e 's/\[NS_EXTRA\(NSImage, self\)->_representations addObject: rep\];/addRep(rep);/'
} >"$temp/inits.inc"

cat >"$temp/probe.c" <<'PROBE'
#include <limits.h>
#include <setjmp.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef signed char BOOL;
#define YES 1
#define NO 0
typedef void *CGImageRef, *CGDataProviderRef, *CGColorSpaceRef;
typedef const void *CFDataRef;
typedef uint32_t CGBitmapInfo;
#define nil 0
enum { kCGImageAlphaNone = 0, kCGImageAlphaLast = 3, kCGImageAlphaFirst = 4, kCGImageAlphaOnly = 7,
       kCGBitmapFloatComponents = 1 << 8, NSAlphaNonpremultipliedBitmapFormat = 2,
       NSFloatingPointSamplesBitmapFormat = 4 };
typedef struct { size_t width, height, bytesPerRow, bitsPerPixel; } Image;
enum { kCGBitmapAlphaInfoMask = 31, kCGBitmapByteOrderMask = 0x7000, kCGBitmapByteOrderDefault = 0,
       kCGBitmapByteOrder16Little = 1 << 12, kCGBitmapByteOrder32Little = 2 << 12, kCGBitmapByteOrder16Big = 3 << 12,
       kCGBitmapByteOrder32Big = 4 << 12,
       kCGImageAlphaPremultipliedLast = 1, kCGImageAlphaPremultipliedFirst,
       kCGImageAlphaNoneSkipLast = 5, kCGImageAlphaNoneSkipFirst, NSAlphaFirstBitmapFormat = 1,
       kCGRenderingIntentDefault = 0 };

typedef struct {
    int _bytesPerRow, _pixelsHigh, _pixelsWide, _bitsPerSample, _samplesPerPixel, _bitsPerPixel, _bitmapFormat, _hasAlpha;
    BOOL _freeWhenDone, _isPlanar;
    unsigned char **_bitmapPlanes;
    CGImageRef _cgImage;
    struct { double width, height; } _size;
    const void *_colorSpaceName;
} Rep;
#define NS_EXTRA(cls, object) (object)
#define _bytesPerRow self->_bytesPerRow
#define _pixelsHigh self->_pixelsHigh
#define _pixelsWide self->_pixelsWide
#define _bitsPerSample self->_bitsPerSample
#define _samplesPerPixel self->_samplesPerPixel
#define _bitsPerPixel self->_bitsPerPixel
#define _bitmapFormat self->_bitmapFormat
#define _hasAlpha self->_hasAlpha
#define _size self->_size
#define _colorSpaceName self->_colorSpaceName

static jmp_buf raised;
#define RAISE() longjmp(raised, 1)
#define NSUnimplementedMethod() abort()

static unsigned long long asked, imageLength;
static int refuse;
/* what the image's provider gives: allocated to its exact length, so that the sanitizer sees a read past it */
static unsigned char *imageBytes;
static long dataLength;
static int bitsPerPixel = 8, bitsPerComponent = 8;
static CGBitmapInfo byteOrder = kCGBitmapByteOrder32Little;

static void *NSZoneCalloc(void *zone, size_t count, size_t size) {
    (void) zone;
    if (size == 1)
        asked = count;
    if (size == 1 && (count > 1 << 20 || refuse > 0)) {
        refuse--;
        return NULL;
    }
    return calloc(count, size);
}

static int retained, released, releasedReps, added;
static CGImageRef CGImageRetain(CGImageRef image) { retained++; return image; }
static void CGImageRelease(CGImageRef image) { (void) image; released++; }
static size_t CGImageGetWidth(CGImageRef image) { return ((Image *) image)->width; }
static size_t CGImageGetHeight(CGImageRef image) { return ((Image *) image)->height; }
static size_t CGImageGetBytesPerRow(CGImageRef image) { return ((Image *) image)->bytesPerRow; }
static void *CGImageGetColorSpace(CGImageRef image) { return image; }
static size_t CGColorSpaceGetNumberOfComponents(void *space) { (void) space; return 3; }
static int CGImageGetBitsPerComponent(CGImageRef image) { (void) image; return bitsPerComponent; }
static int CGImageGetAlphaInfo(CGImageRef image) { (void) image; return kCGImageAlphaNone; }
static void release(Rep *rep) { (void) rep; releasedReps++; }
static CGBitmapInfo CGImageGetBitmapInfo(CGImageRef image) { (void) image; return byteOrder; }
/* an image made for a copy leaves its pixel size to the case that runs */
static size_t CGImageGetBitsPerPixel(CGImageRef image) {
    size_t own = ((Image *) image)->bitsPerPixel;
    return own != 0 ? own : (size_t) bitsPerPixel;
}
static CGDataProviderRef CGImageGetDataProvider(CGImageRef image) { return image; }
static CFDataRef CGDataProviderCopyData(CGDataProviderRef provider) { return imageBytes != NULL ? provider : NULL; }
static const unsigned char *CFDataGetBytePtr(CFDataRef data) {
    if (data == NULL)
        abort();
    return imageBytes;
}
static long CFDataGetLength(CFDataRef data) {
    if (data == NULL)
        abort();
    return dataLength;
}
static void CFRelease(CFDataRef data) {
    if (data == NULL)
        abort();
}
static CGDataProviderRef CGDataProviderCreateWithData(void *info, const void *data, size_t size, void *release) {
    (void) info, (void) release;
    imageLength = size;
    return (void *) data;
}
static void CGDataProviderRelease(CGDataProviderRef provider) { (void) provider; }
#define CGImageCreate(...) ((CGImageRef) 0)

#include "helpers.inc"
#include "methods.inc"

static Rep *newRep(CGImageRef image);
static void addRep(Rep *rep) { added += rep != NULL ? 1 : 100; }
#include "inits.inc"
/* the fields are named plainly from here on */
#undef _bytesPerRow
#undef _pixelsHigh
#undef _pixelsWide
#undef _bitsPerSample
#undef _samplesPerPixel
#undef _bitsPerPixel
#undef _bitmapFormat
#undef _hasAlpha
#undef _size
#undef _colorSpaceName

static Rep *newRep(CGImageRef image) {
    static Rep rep;
    return initWithCGImage(&rep, image);
}

static int failures, checks;
static void check(int ok, const char *what) {
    printf("%s %s (asked for %llu)\n", ok ? "ok  " : "FAIL", what, asked);
    failures += !ok;
    checks++;
}

/* 1 when -createBitmapIfNeeded raised */
static int create(Rep *rep) {
    asked = 0;
    if (setjmp(raised))
        return 1;
    createBitmapIfNeeded(rep);
    return 0;
}

static void provide(long length) {
    free(imageBytes);
    imageBytes = length < 0 ? NULL : malloc(length);
    dataLength = length < 0 ? 0 : length;
    for (long i = 0; i < length; i++)
        imageBytes[i] = (unsigned char) (i % 251 + 1);
}

static Rep fromImage(int rowBytes, int rows) {
    static Image image;
    Rep rep = {0};
    rep._bytesPerRow = rowBytes;
    rep._pixelsHigh = rows;
    rep._cgImage = &image;
    return rep;
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);

    static const struct { Image image; int fits; const char *what; } images[] = {
        {{(1u << 30) + 4, 1, (1ULL << 32) + 16, 32}, 0, "a row length that int truncates to 16 is refused"},
        {{1ULL << 31, 1, 1ULL << 28, 1}, 0, "a width over INT_MAX is refused"},
        {{1, 1ULL << 31, 16, 8}, 0, "a height over INT_MAX is refused"},
        {{8, 1, 16, 1ULL << 61}, 0, "a pixel size over INT_MAX is refused"},
        {{1000, 1, 16, 32}, 0, "a row shorter than its pixels is refused"},
        {{3, 1, 1, 3}, 0, "a row one bit short of its pixels is refused"},
        {{3, 1, 2, 3}, 1, "a row that just holds its pixels is accepted"},
        {{INT_MAX, INT_MAX, INT_MAX, 8}, 1, "INT_MAX geometry is accepted"},
    };
    for (int i = 0; i < 8; i++) {
        Image image = images[i].image;
        Rep made = {0};
        retained = releasedReps = added = 0;
        Rep *got = initWithCGImage(&made, &image);
        check(images[i].fits ? got == &made && made._bytesPerRow == (int) image.bytesPerRow && retained == 1
                             : got == NULL && releasedReps == 1 && retained == 0,
              images[i].what);
        imageInitWithCGImage(&made, &image);
        check(added == images[i].fits, "NSImage adds a representation only when there is one");
        released = 0;
        initWithData(&made, &image);
        check(released == 1, "-initWithData: releases its image");
    }
    provide(1 << 16);
    Rep rep = fromImage(16, 3);
    int threw = create(&rep);
    check(!threw && asked == 48 && rep._bitmapPlanes[0][47] == imageBytes[47], "a small image is copied");

    /* rows * bytesPerRow: 2^31 is negative as an int, 2^32 is 0, 2^32 + 64 KiB is 64 KiB */
    static const struct { int rowBytes, rows; const char *what; } large[] = {
        {65536, 32768, "a plane of 2 GiB is asked for in full and refused"},
        {131072, 32768, "a plane of 4 GiB is asked for in full and refused"},
        {65536, 65537, "a plane of 4 GiB and 64 KiB is asked for in full and refused"},
    };
    for (int i = 0; i < 3; i++) {
        rep = fromImage(large[i].rowBytes, large[i].rows);
        threw = create(&rep);
        check(threw && asked == (unsigned long long) large[i].rowBytes * large[i].rows, large[i].what);
    }

    rep = fromImage(16, 3);
    refuse = 1;
    threw = create(&rep);
    check(threw, "a refused plane raises");
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][47] == imageBytes[47], "the next access still copies the image");
    rep._bitmapPlanes[0][0] = 0;
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][0] == 0, "a later access keeps the written pixels");

    provide(-1);
    rep = fromImage(16, 3);
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][0] == 0 && rep._bitmapPlanes[0][47] == 0, "no provider data gives a zero plane");

    provide(20);
    rep = fromImage(16, 3);
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][19] == imageBytes[19] && rep._bitmapPlanes[0][20] == 0 &&
              rep._bitmapPlanes[0][47] == 0,
          "short provider data fills the start of the plane, the rest is zero");

    /* 32 bit sources in another component order are converted a whole pixel at a time */
    bitsPerPixel = 32;
    provide(8);
    rep = fromImage(5, 1);
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][0] == imageBytes[2] && rep._bitmapPlanes[0][4] == 0,
          "a plane of 5 bytes takes one pixel");

    provide(22);
    rep = fromImage(16, 3);
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][16] == imageBytes[18] && rep._bitmapPlanes[0][20] == 0,
          "a pixel cut short in the data stays zero");

    /* wide samples get the byte order of the host, also in rows that end within a sample */
    bitsPerPixel = bitsPerComponent = 16;
    byteOrder = kCGBitmapByteOrder16Big;
    provide(13);
    rep = fromImage(5, 3);
    threw = create(&rep);
    check(!threw && ((uint16_t *) rep._bitmapPlanes[0])[0] == 0x0102 && rep._bitmapPlanes[0][4] == imageBytes[4] &&
              rep._bitmapPlanes[0][5] == imageBytes[6] && rep._bitmapPlanes[0][12] == imageBytes[12],
          "16-bit samples are swapped row by row");
    bitsPerPixel = bitsPerComponent = 32;
    byteOrder = kCGBitmapByteOrderDefault;
    rep = fromImage(4, 3);
    threw = create(&rep);
    check(!threw && ((uint32_t *) rep._bitmapPlanes[0])[0] == 0x01020304, "32-bit samples are swapped");
    byteOrder = kCGBitmapByteOrder16Big;
    rep = fromImage(4, 3);
    threw = create(&rep);
    check(!threw && rep._bitmapPlanes[0][0] == imageBytes[0], "an order that also exchanges samples is kept");
    bitsPerPixel = bitsPerComponent = 8;
    byteOrder = kCGBitmapByteOrder32Little;
    provide(1 << 16);

    /* planes the caller owns: only their length is computed */
    unsigned char borrowed = 0, *planes[1] = {&borrowed};
    Rep own = {0};
    own._bytesPerRow = 65536;
    own._pixelsHigh = 65537;
    own._bitsPerSample = 8;
    own._bitmapPlanes = planes;
    createCGImageIfNeeded(&own);
    asked = imageLength;
    check(imageLength == 65536ULL * 65537, "the image of a large plane gets its full length");

    return failures != 0 || checks != 39;
}
PROBE
${CC:-cc} -w -g -fsanitize=address,undefined -fno-sanitize-recover=undefined -I"$temp" "$temp/probe.c" -o "$temp/probe"
# the planes are never freed here
ASAN_OPTIONS=detect_leaks=0 "$temp/probe"
echo "PASS: bitmap plane sizes"
