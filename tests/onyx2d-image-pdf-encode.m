// Checks the samples O2Image puts into a PDF image stream: it reads no further
// than the image's data, rows the data does not hold are zeros, a last row
// without its padding is there, and one component samples stay packed as the
// dictionary describes them.
// Run tests/onyx2d-image-pdf-encode.sh, which extracts the method from
// Onyx2D/O2Image+PDF.m.

#include "onyx2d-image-pdf-encode-stubs.h"

typedef struct {
    const char *name;
    size_t width, height, bitsPerComponent, bitsPerPixel, bytesPerRow;
    int components; // 0: no color space
    O2BitmapInfo info;
    // where red, green and blue are in a pixel of 8 bit components
    int checkValues;
    size_t channel[3];
} Layout;

static size_t rowBytes(const Layout *l) {
    return (l->width * l->bitsPerPixel + 7) / 8;
}

// An image whose data is exactly `length` bytes, so that any read past it is
// caught. No byte of it is zero.
static O2Image *makeImage(const Layout *l, size_t length) {
    O2Image *image = (O2Image *) class_createInstance([O2Image class], 0);
    image->_width = l->width;
    image->_height = l->height;
    image->_bitsPerComponent = l->bitsPerComponent;
    image->_bitsPerPixel = l->bitsPerPixel;
    image->_bytesPerRow = l->bytesPerRow;
    image->_bitmapInfo = l->info;
    image->_read_argb8u = image;
    if (l->components != 0) {
        image->_colorSpace = (O2ColorSpace *) class_createInstance([O2ColorSpace class], 0);
        image->_colorSpace->components = l->components;
    }
    unsigned char *bytes = malloc(length);
    for (size_t i = 0; i < length; i++)
        bytes[i] = 1 + i % 251;
    image->_directBytes = bytes;
    image->_directLength = length;
    return image;
}

static size_t inflated(const Buffer *stream, uint8_t *out, size_t capacity) {
    uLongf length = capacity;
    if (stream->length == 0)
        return 0;
    if (uncompress(out, &length, stream->bytes, stream->length) != Z_OK)
        abort();
    return length;
}

static uint8_t actual[1 << 20];

// One component images: the stream holds the rows as packed in the data, the
// rows the data does not hold as zeros, 16 bit samples big-endian.
static int checkPacked(const Layout *l, size_t length) {
    O2Image *image = makeImage(l, length);
    [image encodeReferenceWithContext: (O2PDFContext *) class_createInstance([O2PDFContext class], 0)];

    size_t row = rowBytes(l);
    int swap = l->bitsPerComponent == 16 && (l->info & kO2BitmapByteOrderMask) == kO2BitmapByteOrder16Little;
    size_t got = inflated(&streams[0], actual, sizeof(actual));
    if (got != row * l->height) {
        printf("FAIL: %s, %zu bytes of data: %zu sample bytes, expected %zu\n", l->name, length, got,
               row * l->height);
        return 1;
    }
    for (size_t y = 0; y < l->height; y++) {
        BOOL there = y * l->bytesPerRow + row <= length;
        for (size_t x = 0; x < row; x++) {
            uint8_t expected = there ? image->_directBytes[y * l->bytesPerRow + (x ^ swap)] : 0;
            if (actual[y * row + x] != expected) {
                printf("FAIL: %s, %zu bytes of data: row %zu byte %zu is %d, expected %d\n", l->name, length, y, x,
                       actual[y * row + x], expected);
                return 1;
            }
        }
    }
    return 0;
}

// Gray with alpha: the first byte of each pixel, zeros for the rows that are
// missing.
static int checkGrayAlpha(const Layout *l, size_t length) {
    O2Image *image = makeImage(l, length);
    [image encodeReferenceWithContext: (O2PDFContext *) class_createInstance([O2PDFContext class], 0)];

    size_t pixels = l->width * l->height;
    if (inflated(&streams[0], actual, sizeof(actual)) != pixels ||
        inflated(&streams[1], actual + pixels, sizeof(actual) - pixels) != pixels) {
        printf("FAIL: %s: wrong sample count\n", l->name);
        return 1;
    }
    for (size_t i = 0; i < l->width * l->height; i++) {
        size_t row = i / l->width * l->bytesPerRow;
        BOOL hasRow = row + rowBytes(l) <= length;
        uint8_t expected = hasRow ? image->_directBytes[row + i % l->width * 2] : 0;
        uint8_t alpha = hasRow ? image->_directBytes[row + i % l->width * 2 + 1] : 0;
        if (actual[i] != expected || actual[pixels + i] != alpha) {
            printf("FAIL: %s, %zu bytes of data: sample %zu color/alpha %u/%u, expected %u/%u\n",
                   l->name, length, i, actual[i], actual[pixels + i], expected, alpha);
            return 1;
        }
    }
    return 0;
}

// Every other image: three bytes a pixel, zeros for the rows that are missing.
static int checkRGB(const Layout *l, size_t length) {
    O2Image *image = makeImage(l, length);
    [image encodeReferenceWithContext: (O2PDFContext *) class_createInstance([O2PDFContext class], 0)];

    size_t row = l->width * 3;
    size_t got = inflated(&streams[0], actual, sizeof(actual));
    if (got != row * l->height) {
        printf("FAIL: %s, %zu bytes of data: %zu sample bytes, expected %zu\n", l->name, length, got,
               row * l->height);
        return 1;
    }
    for (size_t y = 0; y < l->height; y++) {
        BOOL there = y * l->bytesPerRow + rowBytes(l) <= length;
        for (size_t x = 0; x < row; x++) {
            size_t offset = y * l->bytesPerRow + x / 3 * (l->bitsPerPixel / 8) + l->channel[x % 3];
            unsigned expected = !there ? 0 : l->checkValues ? image->_directBytes[offset] : 200;
            if (there && l->checkValues && (l->info & kO2BitmapAlphaInfoMask) == kO2ImageAlphaPremultipliedLast)
                expected = O2UnpremultiplySample(expected, image->_directBytes[offset - l->channel[x % 3] + 3], 255);
            if (actual[y * row + x] != expected) {
                printf("FAIL: %s, %zu bytes of data: row %zu byte %zu is %d, expected %d\n", l->name, length, y, x,
                       actual[y * row + x], expected);
                return 1;
            }
        }
    }
    return 0;
}

// Runs one case in a child, so that one read out of bounds does not hide the
// other cases.
static int run(int (*check)(const Layout *, size_t), const Layout *l, size_t length) {
    int status = 0;
    fflush(stdout);
    pid_t child = fork();
    if (child == 0) {
        int failed = check(l, length);
        fflush(stdout);
        _exit(failed);
    }
    if (child < 0 || waitpid(child, &status, 0) != child)
        abort();
    if (status == 0)
        return 0;
    printf("FAILED case: %s, %zu bytes of data\n", l->name, length);
    return 1;
}

// All the data, the last row without its padding, then ever less of it.
static int runLengths(int (*check)(const Layout *, size_t), const Layout *l) {
    size_t row = rowBytes(l);
    size_t whole = (l->height - 1) * l->bytesPerRow + row;
    size_t lengths[] = {l->height * l->bytesPerRow, whole, whole - 1, row, row - 1, 0};
    int failures = 0;
    for (size_t i = 0; i < sizeof(lengths) / sizeof(lengths[0]); i++)
        failures += run(check, l, lengths[i]);
    return failures;
}

static int checkRowsShorterThanWidth(const Layout *l, size_t length) {
    O2Image *image = makeImage(l, length);
    [image encodeReferenceWithContext: (O2PDFContext *) class_createInstance([O2PDFContext class], 0)];
    return inflated(&streams[0], actual, sizeof(actual)) != rowBytes(l) * l->height;
}

static int checkMask(const Layout *l, size_t length) {
    Layout gray = {"masked image", 9, 3, 8, 8, 12, 1, kO2ImageAlphaNone};
    O2Image *image = makeImage(&gray, 36);
    image->_mask = makeImage(l, length);
    image->_mask->_isMask = YES;
    [image encodeReferenceWithContext: (O2PDFContext *) class_createInstance([O2PDFContext class], 0)];

    // The mask is encoded from within the image, so its stream is the second.
    size_t row = rowBytes(l);
    size_t got = inflated(&streams[1], actual, sizeof(actual));
    if (inflated(&streams[0], actual + got, sizeof(actual) - got) != 9 * 3 || got != row * l->height) {
        printf("FAIL: %s: wrong sample count\n", l->name);
        return 1;
    }
    for (size_t i = 0; i < got; i++)
        if (i / row * l->bytesPerRow + row > length && actual[i] != 0) {
            printf("FAIL: %s: the missing rows of the mask are not zero\n", l->name);
            return 1;
        }
    return 0;
}

// A row whose size cannot be counted or allocated: no object, and no read.
static int checkRefused(const Layout *l, size_t length) {
    O2Image *image = makeImage(l, length);
    O2PDFContext *context = (O2PDFContext *) class_createInstance([O2PDFContext class], 0);
    if ([image encodeReferenceWithContext: context] == nil)
        return 0;
    printf("FAIL: %s: not refused\n", l->name);
    return 1;
}

static int checkRefusedMask(const Layout *l, size_t length) {
    Layout gray = {"masked image", 9, 3, 8, 8, 12, 1, kO2ImageAlphaNone};
    O2Image *image = makeImage(&gray, 36);
    image->_mask = makeImage(l, length);
    O2PDFContext *context = (O2PDFContext *) class_createInstance([O2PDFContext class], 0);
    if ([image encodeReferenceWithContext: context] == nil)
        return 0;
    printf("FAIL: %s: an image with such a mask is not refused\n", l->name);
    return 1;
}

static int checkEmpty(const Layout *l, size_t length) {
    O2Image *image = makeImage(l, length);
    [image encodeReferenceWithContext: (O2PDFContext *) class_createInstance([O2PDFContext class], 0)];
    return inflated(&streams[0], actual, sizeof(actual)) != 0;
}

int main(void) {
    static const Layout packed[] = {
        {"gray 1 bit", 11, 3, 1, 1, 4, 1, kO2ImageAlphaNone},
        {"gray 2 bit", 7, 3, 2, 2, 4, 1, kO2ImageAlphaNone},
        {"gray 4 bit", 5, 3, 4, 4, 5, 1, kO2ImageAlphaNone},
        {"gray 8 bit", 5, 3, 8, 8, 8, 1, kO2ImageAlphaNone},
        {"gray 16 bit", 5, 3, 16, 16, 12, 1, kO2ImageAlphaNone},
        {"gray 16 bit little-endian", 5, 3, 16, 16, 12, 1, kO2ImageAlphaNone | kO2BitmapByteOrder16Little},
        {"RGB 16 bit", 5, 3, 16, 48, 32, 3, kO2ImageAlphaNone},
        {"RGB 16 bit little-endian", 5, 3, 16, 48, 32, 3, kO2ImageAlphaNone | kO2BitmapByteOrder16Little},
        {"indexed 1 bit", 11, 3, 1, 1, 4, -1, kO2ImageAlphaNone},
        {"indexed 8 bit", 5, 3, 8, 8, 8, -1, kO2ImageAlphaNone},
        {"CMYK 8 bit", 5, 3, 8, 32, 24, 4, kO2ImageAlphaNone},
        {"gray 1 bit, large", 3000, 200, 1, 1, 376, 1, kO2ImageAlphaNone},
        {"gray 8 bit, large", 500, 300, 8, 8, 500, 1, kO2ImageAlphaNone},
    };
    static const Layout rgb[] = {
        {"RGB 1 bit", 9, 3, 1, 3, 5, 3, kO2ImageAlphaNone},
        {"RGBA 2 bit", 5, 3, 2, 8, 6, 3, kO2ImageAlphaPremultipliedLast},
        {"RGB 4 bit", 5, 3, 4, 12, 9, 3, kO2ImageAlphaNone},
        {"RGBA 4 bit", 5, 3, 4, 16, 12, 3, kO2ImageAlphaPremultipliedLast},
        {"RGB 5 bit", 5, 3, 5, 16, 12, 3, kO2ImageAlphaNoneSkipFirst},
        {"RGB 8 bit", 5, 3, 8, 24, 16, 3, kO2ImageAlphaNone, 1, {0, 1, 2}},
        {"ARGB 8 bit", 5, 3, 8, 32, 24, 3, kO2ImageAlphaFirst, 1, {1, 2, 3}},
        {"RGBA 8 bit", 5, 3, 8, 32, 24, 3, kO2ImageAlphaPremultipliedLast, 1, {0, 1, 2}},
        {"BGRA 8 bit", 5, 3, 8, 32, 24, 3, kO2ImageAlphaFirst | kO2BitmapByteOrder32Little, 1, {2, 1, 0}},
        {"ABGR 8 bit", 5, 3, 8, 32, 24, 3, kO2ImageAlphaLast | kO2BitmapByteOrder32Little, 1, {3, 2, 1}},
        {"CMYK 16 bit", 5, 3, 16, 64, 48, 4, kO2ImageAlphaNone},
        {"CMYK and alpha 8 bit", 5, 3, 8, 40, 28, 4, kO2ImageAlphaLast},
        {"alpha only 8 bit", 5, 3, 8, 8, 8, 0, kO2ImageAlphaOnly},
    };
    static const Layout grayAlpha = {"gray and alpha 8 bit", 5, 3, 8, 16, 12, 1, kO2ImageAlphaLast};
    static const Layout shortRows = {"rows shorter than the width", 40, 3, 8, 8, 4, 1, kO2ImageAlphaNone};
    static const Layout mask = {"1 bit mask", 11, 3, 1, 1, 4, 1, kO2ImageAlphaNone};
    static const Layout noColumns = {"no columns", 0, 3, 8, 8, 4, 1, kO2ImageAlphaNone};
    static const Layout noRows = {"no rows", 5, 0, 8, 32, 20, 3, kO2ImageAlphaLast};
    // the bits of a row wrap a size_t to 32
    static const Layout wrapping = {"width that wraps", SIZE_MAX / 32 + 2, 1, 8, 32, 4, 3, kO2ImageAlphaLast};
    static const Layout huge = {"row too large to allocate", (size_t) 1 << 50, 1, 8, 32, 4, 3, kO2ImageAlphaLast};
    int failures = 0;

    for (size_t i = 0; i < sizeof(packed) / sizeof(packed[0]); i++)
        failures += runLengths(checkPacked, &packed[i]);
    for (size_t i = 0; i < sizeof(rgb) / sizeof(rgb[0]); i++)
        failures += runLengths(checkRGB, &rgb[i]);
    failures += runLengths(checkGrayAlpha, &grayAlpha);
    failures += run(checkRowsShorterThanWidth, &shortRows, 48);
    failures += run(checkMask, &mask, 3);
    failures += run(checkMask, &mask, 2 + 4);
    failures += run(checkRefused, &wrapping, 4);
    failures += run(checkRefused, &huge, 4);
    failures += run(checkRefusedMask, &wrapping, 4);
    failures += run(checkEmpty, &noColumns, 0);
    failures += run(checkEmpty, &noRows, 0);
    if (failures != 0) {
        printf("%d cases failed\n", failures);
        return 1;
    }
    printf("PASS: the PDF image samples stay inside the data\n");
    return 0;
}
