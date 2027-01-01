// BMP files through ImageIO: the order of the rows.
// The files are built here. The expected pixels are what macOS 26 gives.
// Build: cc -o bmp imageio-bmp-rows-and-damage.c -framework ImageIO \
//     -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>

static unsigned char file[4096];
static size_t length;
static int bad;

static void put(unsigned value, int bytes) {
    for (; bytes > 0; bytes--, value >>= 8)
        file[length++] = value & 0xff;
}

static void header(int width, int height, int bpp, unsigned offset) {
    memset(file, 0, sizeof(file));
    length = 0;
    put('B' | 'M' << 8, 2);
    put(86, 4);
    put(0, 4);
    put(offset, 4);
    put(40, 4);
    put(width, 4);
    put(height, 4);
    put(1, 2);
    put(bpp, 2);
    put(0, 4);
    put(32, 4);
    put(2835, 4);
    put(2835, 4);
    put(0, 4);
    put(0, 4);
}

// two pixels in each row, every row another color
static void rows(int count) {
    for (int i = 0; i < count; i++) {
        put(0x332211 + i * 0x101010, 3);
        put(0x665544 + i * 0x101010, 3);
        put(0, 2);
    }
}

// wanted: "WxH" and the pixels, "none" for no image
static void check(const char *name, const char *wanted) {
    char got[256] = "none";
    unsigned char pixels[8 * 8 * 4] = {0};
    CFDataRef data = CFDataCreate(NULL, file, length);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;

    if (image != NULL) {
        size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
        int n = snprintf(got, sizeof(got), "%zux%zu", width, height);
        if (width <= 8 && height <= 8) {
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGContextRef context = CGBitmapContextCreate(
                    pixels, width, height, 8, width * 4, space,
                    kCGImageAlphaPremultipliedLast);
            CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
            for (size_t i = 0; i < width * height && n < (int) sizeof(got) - 10; i++)
                n += snprintf(got + n, sizeof(got) - n, " %02x%02x%02x%02x",
                              pixels[i * 4], pixels[i * 4 + 1],
                              pixels[i * 4 + 2], pixels[i * 4 + 3]);
            CGContextRelease(context);
            CGColorSpaceRelease(space);
        }
        CGImageRelease(image);
    }
    if (source != NULL)
        CFRelease(source);
    CFRelease(data);
    if (strcmp(got, wanted) != 0) {
        printf("FAIL: %s\n  got    %s\n  wanted %s\n", name, got, wanted);
        bad++;
    }
}

int main(void) {
    header(2, 4, 24, 54), rows(4);
    check("bottom row first", "2x4 635241ff 968574ff 534231ff 867564ff 433221ff 766554ff 332211ff 665544ff");
    header(2, -4, 24, 54), rows(4);
    check("top row first", "2x4 332211ff 665544ff 433221ff 766554ff 534231ff 867564ff 635241ff 968574ff");
    header(2, 3, 24, 54), rows(3);
    check("odd number of rows", "2x3 534231ff 867564ff 433221ff 766554ff 332211ff 665544ff");

    printf(bad ? "FAIL: %d\n" : "PASS: BMP rows\n", bad);
    return bad != 0;
}
