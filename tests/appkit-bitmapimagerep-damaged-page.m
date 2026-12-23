// +imageRepsWithData: of a TIFF with a page that cannot be decoded (a compression libtiff does not know)
// still returns the pages after it, wherever the bad page is. The files are built here.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, ...) \
    do { \
        if (!(cond)) { \
            fprintf(stderr, "FAIL line %d: ", __LINE__); \
            fprintf(stderr, __VA_ARGS__); \
            fputc('\n', stderr); \
            failures++; \
        } \
    } while (0)

static void put(NSMutableData *data, uint32_t value, int bytes) {
    for (int i = 0; i < bytes; i++) {
        unsigned char byte = (value >> (8 * i)) & 0xff;
        [data appendBytes: &byte length: 1];
    }
}

static void putEntry(NSMutableData *data, uint32_t tag, uint32_t type, uint32_t count, uint32_t value) {
    put(data, tag, 2);
    put(data, type, 2);
    put(data, count, 4);
    put(data, value, 4);
}

// A little-endian TIFF of one-row RGB pages; page i is i + 1 pixels wide, and damaged when bit i of `bad` is set.
static NSData *makeTIFF(int pages, unsigned bad) {
    enum { kShort = 3, kLong = 4, kBitsOffset = 8, kPixelsOffset = 14, kPixelBytes = 9 };
    const uint32_t directorySize = 2 + 9 * 12 + 4, firstDirectory = kPixelsOffset + kPixelBytes;
    NSMutableData *data = [NSMutableData data];

    put(data, 'I' | 'I' << 8, 2);
    put(data, 42, 2);
    put(data, firstDirectory, 4);
    for (int i = 0; i < 3; i++)
        put(data, 8, 2);
    for (int i = 0; i < kPixelBytes; i++)
        put(data, 10 * (i + 1), 1);

    for (int i = 0; i < pages; i++) {
        put(data, 9, 2);
        putEntry(data, 256, kLong, 1, i + 1);
        putEntry(data, 257, kLong, 1, 1);
        putEntry(data, 258, kShort, 3, kBitsOffset);
        putEntry(data, 259, kShort, 1, (bad & (1u << i)) ? 0x7777 : 1);
        putEntry(data, 262, kShort, 1, 2);
        putEntry(data, 273, kLong, 1, kPixelsOffset);
        putEntry(data, 277, kShort, 1, 3);
        putEntry(data, 278, kLong, 1, 1);
        putEntry(data, 279, kLong, 1, (i + 1) * 3);
        put(data, i + 1 < pages ? firstDirectory + (i + 1) * directorySize : 0, 4);
    }
    return data;
}

int main(void) {
    @autoreleasepool {
        NSArray *reps = [NSBitmapImageRep imageRepsWithData: makeTIFF(2, 1)];
        CHECK([reps count] == 1 && [[reps objectAtIndex: 0] pixelsWide] == 2, "bad first page: %lu reps",
              (unsigned long) [reps count]);

        reps = [NSBitmapImageRep imageRepsWithData: makeTIFF(3, 2)];
        CHECK([reps count] == 2 && [[reps objectAtIndex: 0] pixelsWide] == 1 &&
                      [[reps objectAtIndex: 1] pixelsWide] == 3,
              "bad middle page: %lu reps", (unsigned long) [reps count]);
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS: a page that cannot be decoded does not hide the pages after it");
    return 0;
}
