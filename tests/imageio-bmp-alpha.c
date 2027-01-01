// The fourth byte of the pixels in BMP files of 32 bits. The files are built here, the expected pixels are what macOS 26 gives.
// cc -o t imageio-bmp-alpha.c -framework ImageIO -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>

static unsigned char file[256];
static size_t length;

static void put(unsigned value, int bytes) {
    for (; bytes > 0; bytes--, value >>= 8)
        file[length++] = value & 0xff;
}

// Two pixels, 332211 and 665544, with a fourth byte each. masks: compression 3, and where the header has room, alphaMask.
static void make(int headerSize, int masks, unsigned alphaMask, unsigned first, unsigned second) {
    size_t start = 14 + headerSize + (headerSize == 40 && masks ? 12 : 0);
    memset(file, 0, sizeof(file));
    length = 0;
    put('B' | 'M' << 8, 2);
    put((unsigned) start + 8, 4);
    put(0, 4);
    put((unsigned) start, 4);
    put(headerSize, 4);
    put(2, 4);
    put(1, 4);
    put(1, 2);
    put(32, 2);
    put(masks ? 3 : 0, 4);
    put(8, 4);
    length = 54;
    if (masks) {
        put(0xff0000, 4);
        put(0x00ff00, 4);
        put(0x0000ff, 4);
        if (headerSize > 40)
            put(alphaMask, 4);
    }
    length = start;
    put(0x332211 | first << 24, 4);
    put(0x665544 | second << 24, 4);
}

// Two pixels that name the colors of a table behind a long header.
static void makeTable(void) {
    make(108, 0, 0, 0, 0);
    file[10] += 8;
    file[28] = 8;
    file[46] = 2;
    length = 14 + 108;
    put(0x332211, 4);
    put(0x665544, 4);
    put(0x0100, 4);
}

static void draw(char *got, size_t size) {
    unsigned char pixels[8] = {0};
    CFDataRef data = CFDataCreate(NULL, file, length);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    snprintf(got, size, "none");
    if (image) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixels, 2, 1, 8, 8, space, kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(context, CGRectMake(0, 0, 2, 1), image);
        snprintf(got, size, "%02x%02x%02x%02x %02x%02x%02x%02x", pixels[0], pixels[1], pixels[2], pixels[3], pixels[4],
                 pixels[5], pixels[6], pixels[7]);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        CGImageRelease(image);
    }
    if (source)
        CFRelease(source);
    CFRelease(data);
}

int main(void) {
    static const char opaque[] = "332211ff 665544ff", half[] = "1a110980 00000000", clear[] = "00000000 00000000";
    static const struct {
        int headerSize, masks;
        unsigned alphaMask, first, second;
        const char *wanted;
    } tests[] = {
            // the short header knows no alpha
            {40, 0, 0, 0, 0, opaque},
            {40, 0, 0, 0x80, 0, opaque},
            {40, 1, 0, 0x80, 0, opaque},
            // without compression: alpha, unless all of it is zero
            {56, 0, 0, 0, 0, opaque},
            {56, 0, 0, 0x80, 0, half},
            {108, 0, 0, 0, 0, opaque},
            {108, 0, 0, 0x80, 0, half},
            // with masks: what the alpha mask says
            {56, 1, 0, 0x80, 0, opaque},
            {56, 1, 0xff000000, 0x80, 0, half},
            {56, 1, 0xff000000, 0, 0, clear},
            {108, 1, 0, 0x80, 0, opaque},
            {108, 1, 0xff000000, 0x80, 0, half},
            {108, 1, 0xff000000, 0, 0, clear},
            {124, 1, 0xff000000, 0x80, 0, half},
    };
    int failures = 0;
    for (size_t i = 0; i < sizeof(tests) / sizeof(tests[0]); i++) {
        char got[32];
        make(tests[i].headerSize, tests[i].masks, tests[i].alphaMask, tests[i].first, tests[i].second);
        draw(got, sizeof(got));
        if (strcmp(got, tests[i].wanted) != 0) {
            printf("FAIL header %d, %s, alpha mask %x, alpha %x %x: %s, wanted %s\n", tests[i].headerSize,
                   tests[i].masks ? "masks" : "no compression", tests[i].alphaMask, tests[i].first, tests[i].second, got,
                   tests[i].wanted);
            failures++;
        }
    }
    char got[32];
    makeTable();
    draw(got, sizeof(got));
    if (strcmp(got, opaque) != 0) {
        printf("FAIL color table behind a long header: %s\n", got);
        failures++;
    }
    if (failures == 0)
        puts("PASS: BMP alpha");
    return failures != 0;
}
