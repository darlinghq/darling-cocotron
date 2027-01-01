// The rows and colours of GIF frames: interlaced frames of every height from 1 to 17, a frame with its own colour table,
// a transparent colour, and a file without any colour table. The files are built here. Runs on macOS as well.
// cc -o t imageio-gif-rows-and-colors.c -framework ImageIO -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>

enum { kWidth = 5, kMaxHeight = 17 };
enum { kInterlaced = 1, kFileTable = 2, kFrameTable = 4, kTransparent = 8 };

static int failures;
static unsigned char file[4096];
static size_t length;

static void put(unsigned value, int bytes) {
    for (int i = 0; i < bytes; i++)
        file[length++] = (value >> (8 * i)) & 0xff;
}

// Colour i of a table is made of the three bits of i; the frame's own table has them inverted.
static void putTable(int inverted) {
    for (int i = 0; i < 8; i++)
        for (int bit = 0; bit < 3; bit++)
            put(((i ^ (inverted ? 7 : 0)) >> bit & 1) ? 255 : 0, 1);
}

static int colorAt(int x, int y) {
    return (x + y * 3) % 8;
}

static void makeGIF(int height, int options) {
    static const int start[] = {0, 4, 2, 1}, step[] = {8, 8, 4, 2};
    length = 0;
    memcpy(file, "GIF89a", 6);
    length = 6;
    put(kWidth, 2);
    put(height, 2);
    put(options & kFileTable ? 0xf2 : 0x70, 1);
    put(0, 2);
    if (options & kFileTable)
        putTable(0);
    if (options & kTransparent) { // graphic control extension: colour 3 is transparent
        put(0x0104f921, 4);
        put(0, 2);
        put(3, 2);
    }
    put(',', 1);
    put(0, 4);
    put(kWidth, 2);
    put(height, 2);
    put((options & kFrameTable ? 0x82 : 0) | (options & kInterlaced ? 0x40 : 0), 1);
    if (options & kFrameTable)
        putTable(1);
    // Codes of 4 bits; a clear code (8) before every pixel keeps them that long, and 9 ends the data. One pixel is one byte.
    put(3, 1);
    for (int pass = 0; pass < (options & kInterlaced ? 4 : 1); pass++) {
        int first = options & kInterlaced ? start[pass] : 0, delta = options & kInterlaced ? step[pass] : 1;
        for (int y = first; y < height; y += delta) {
            put(kWidth, 1);
            for (int x = 0; x < kWidth; x++)
                put(8 | colorAt(x, y) << 4, 1);
        }
    }
    put(0x0901, 2);
    put(0x3b00, 2);
}

// Draws the first frame; 0 when there is no image.
static int draw(unsigned char *pixels, int height) {
    CFDataRef data = CFDataCreate(NULL, file, length);
    CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
    int ok = image && CGImageGetWidth(image) == kWidth && CGImageGetHeight(image) == (size_t) height;
    memset(pixels, 0, kWidth * 4 * height);
    if (ok) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef context = CGBitmapContextCreate(pixels, kWidth, height, 8, kWidth * 4, space, kCGImageAlphaPremultipliedLast);
        CGContextSetBlendMode(context, kCGBlendModeCopy); // shows what colour a transparent pixel holds
        CGContextDrawImage(context, CGRectMake(0, 0, kWidth, height), image);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
    }
    if (image)
        CGImageRelease(image);
    if (source)
        CFRelease(source);
    CFRelease(data);
    return ok;
}

static void check(const char *name, int height, int options) {
    unsigned char pixels[kWidth * 4 * kMaxHeight];
    makeGIF(height, options);
    if (!draw(pixels, height)) {
        fprintf(stderr, "FAIL %s, height %d: no image\n", name, height);
        failures++;
        return;
    }
    for (int y = 0; y < height; y++)
        for (int x = 0; x < kWidth; x++) {
            int index = colorAt(x, y), shown = options & kFrameTable ? index ^ 7 : index;
            int clear = (options & kTransparent) && index == 3;
            const unsigned char *p = pixels + (y * kWidth + x) * 4;
            for (int c = 0; c < 4; c++)
                if (p[c] != (clear ? 0 : c == 3 || (shown >> c & 1) ? 255 : 0)) {
                    fprintf(stderr, "FAIL %s, height %d: pixel %d,%d is %d %d %d %d\n", name, height, x, y, p[0], p[1], p[2], p[3]);
                    failures++;
                    return;
                }
        }
}

int main(void) {
    for (int height = 1; height <= kMaxHeight; height++)
        check("interlaced", height, kInterlaced | kFileTable);
    check("rows in order", 9, kFileTable);
    check("the frame's own table", 9, kFileTable | kFrameTable);
    check("only the frame's table", 9, kFrameTable);
    check("transparent", 9, kFileTable | kTransparent);

    // No colour is defined, so only the survival is checked: macOS gives an image, Onyx2D none.
    unsigned char pixels[kWidth * 4 * kMaxHeight];
    makeGIF(9, 0);
    draw(pixels, 9);

    if (failures == 0)
        puts("PASS: GIF rows and colours");
    return failures != 0;
}
