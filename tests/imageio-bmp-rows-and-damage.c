// BMP files through ImageIO: the order of the rows, and files that are damaged.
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

// wanted: "WxH" and the pixels, "none" for no image, NULL for any answer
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
    if (wanted != NULL && strcmp(got, wanted) != 0) {
        printf("FAIL: %s\n  got    %s\n  wanted %s\n", name, got, wanted);
        bad++;
    }
}

static void damaged(void) {
    size_t full;

    header(2, 4, 24, 54), rows(4);
    full = length;
    length = full - 8;
    check("last row missing", "2x4 000000ff 000000ff 534231ff 867564ff 433221ff 766554ff 332211ff 665544ff");
    length = full - 20;
    check("ends inside the second row", "2x4 000000ff 000000ff 000000ff 000000ff 000000ff 000000ff 332211ff 665544ff");
    length = 54;
    check("no pixels", "none");

    header(2, 4, 24, 0), rows(4);
    check("offset 0", "none");
    header(2, 4, 24, 10), rows(4);
    check("offset inside the header", "none");
    header(2, 4, 24, 0x80000036u), rows(4);
    check("negative offset", "none");
    header(2, 4, 24, 5000), rows(4);
    check("offset behind the end", "none");

    header(0, 4, 24, 54), rows(4);
    check("width 0", "none");
    header(-2, 4, 24, 54), rows(4);
    check("negative width", "none");
    header(2, 0, 24, 54), rows(4);
    check("height 0", "none");
    header(2, (int) 0x80000000u, 24, 54), rows(4);
    check("smallest height", "none");
    // macOS gives an image for these two, here no image is fine as well
    header(65536, 16385, 24, 54), rows(4);
    check("size behind 32 bits", NULL);
    header(32768, 32768, 24, 54), rows(4);
    check("size of 4 GB", NULL);

    header(2, 1, 8, 62), put(0x0000ff, 4), put(0x00ff00, 4);
    put(0, 1), put(200, 1), put(0, 2);
    check("color behind the table", "2x1 0000ffff 0000ffff");
}

int main(void) {
    header(2, 4, 24, 54), rows(4);
    check("bottom row first", "2x4 635241ff 968574ff 534231ff 867564ff 433221ff 766554ff 332211ff 665544ff");
    header(2, -4, 24, 54), rows(4);
    check("top row first", "2x4 332211ff 665544ff 433221ff 766554ff 534231ff 867564ff 635241ff 968574ff");
    header(2, 3, 24, 54), rows(3);
    check("odd number of rows", "2x3 534231ff 867564ff 433221ff 766554ff 332211ff 665544ff");

    damaged();

    // the short header of OS/2 with a full table, 16 colors of three bytes
    memset(file, 0, sizeof(file)), length = 0;
    put('B' | 'M' << 8, 2), put(78, 4), put(0, 4), put(74, 4);
    put(12, 4), put(2, 2), put(1, 2), put(1, 2), put(4, 2);
    for (int i = 0; i < 16; i++)
        put(0x100000 + i, 3);
    put(0x1f, 1), put(0, 3);
    check("short header", "2x1 100001ff 10000fff");

    printf(bad ? "FAIL: %d\n" : "PASS: BMP rows and damaged files\n", bad);
    return bad != 0;
}
