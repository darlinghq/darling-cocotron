// GIF frames that cover a part of the screen, and what the frames before them leave behind. The files are built here, the
// expected pixels and properties are what macOS 26 gives. Runs on macOS as well.
// cc -o t imageio-gif-canvas.c -framework ImageIO -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <string.h>

static int failures;
static unsigned char file[4096];
static size_t length;
static const char *name;
static CGImageSourceRef source;

static void put(unsigned value, int bytes) {
    for (; bytes > 0; bytes--, value >>= 8)
        file[length++] = value & 0xff;
}

// Starts a file with the colors red, green, blue and white.
static void begin(const char *test, int width, int height) {
    static const unsigned char table[] = {255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255};
    name = test;
    memcpy(file, "GIF89a", 6);
    length = 6;
    put(width, 2);
    put(height, 2);
    put(0x0391, 3); // a table of four, white as the background
    memcpy(file + length, table, sizeof(table));
    length += sizeof(table);
}

// pixels: color numbers, used again from the start when there are too few. No control extension with a negative disposal.
static void frame(int x, int y, int width, int height, int disposal, int transparent, int delay, const char *pixels) {
    if (disposal >= 0) {
        put(0x04f921, 3);
        put(disposal << 2 | (transparent >= 0), 1);
        put(delay, 2);
        put(transparent >= 0 ? transparent : 0, 2);
    }
    put(',', 1);
    put(x, 2);
    put(y, 2);
    put(width, 2);
    put(height, 2);
    put(0, 1);
    // Codes of 4 bits; a clear code (8) before every pixel keeps them that long, and 9 ends the data. One pixel is one byte.
    put(3, 1);
    put(width * height, 1);
    for (int i = 0; i < width * height; i++)
        put(8 | (pixels[i % strlen(pixels)] - '0') << 4, 1);
    put(0x0901, 2);
    put(0, 1);
}

// Ends the file and opens it.
static void end(void) {
    put(';', 1);
    if (source)
        CFRelease(source);
    CFDataRef data = CFDataCreate(NULL, file, length);
    source = CGImageSourceCreateWithData(data, NULL);
    CFRelease(data);
}

static char letter(const unsigned char *p) {
    if (p[3] == 0)
        return p[0] || p[1] || p[2] ? '?' : '.';
    int bits = (p[0] > 200) | (p[1] > 200) << 1 | (p[2] > 200) << 2;
    return "kRG?B??W"[bits];
}

// The picture as one letter for each pixel: k is black, a dot transparent.
static void check(int index, const char *wanted) {
    unsigned char pixels[8 * 8 * 4] = {0};
    char got[128] = "none";
    CGImageRef image = source ? CGImageSourceCreateImageAtIndex(source, index, NULL) : NULL;
    if (image) {
        size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image), n = 0;
        if (width > 8 || height > 8) {
            snprintf(got, sizeof(got), "%zux%zu", width, height);
        } else {
            CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
            CGContextSetBlendMode(context, kCGBlendModeCopy);
            CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
            for (size_t i = 0; i < width * height; i++) {
                if (i && i % width == 0)
                    got[n++] = ' ';
                got[n++] = letter(pixels + i * 4);
            }
            got[n] = 0;
            CGContextRelease(context);
            CGColorSpaceRelease(space);
        }
        CGImageRelease(image);
    }
    if (strcmp(got, wanted) != 0) {
        printf("FAIL %s, frame %d: %s, wanted %s\n", name, index, got, wanted);
        failures++;
    }
}

static void frames(void) {
    for (int disposal = -1; disposal <= 7; disposal++) {
        begin("disposal", 4, 3);
        frame(0, 0, 4, 3, 1, -1, 10, "0");
        frame(1, 1, 2, 1, disposal, -1, 10, "1");
        frame(0, 0, 1, 1, 1, -1, 10, "2");
        end();
        check(0, "RRRR RRRR RRRR");
        check(1, "RRRR RGGR RRRR");
        check(2, disposal < 2 ? "BRRR RGGR RRRR" : disposal == 2 ? "BRRR RkkR RRRR" : "BRRR RRRR RRRR");
    }

    begin("first frame smaller than the screen", 4, 3);
    frame(1, 1, 2, 2, 1, -1, 10, "1");
    frame(0, 0, 1, 1, 1, -1, 10, "2");
    frame(3, 0, 1, 1, 1, -1, 10, "3");
    end();
    check(0, "kkkk kGGk kGGk");
    check(1, "Bkkk kGGk kGGk");
    check(2, "BkkW kGGk kGGk");
    check(0, "kkkk kGGk kGGk"); // back
    check(2, "BkkW kGGk kGGk");
    check(1, "Bkkk kGGk kGGk");

    begin("transparent over a frame", 4, 3);
    frame(0, 0, 4, 3, 1, -1, 10, "0");
    frame(0, 0, 4, 3, 1, 1, 10, "012");
    end();
    check(0, "RRRR RRRR RRRR");
    check(1, "RRBR RBRR BRRB");

    begin("transparent and background", 4, 3);
    frame(0, 0, 4, 3, 2, 1, 10, "01");
    frame(0, 0, 2, 1, 2, 1, 10, "12");
    frame(3, 2, 1, 1, 0, -1, 10, "2");
    end();
    check(0, "R.R. R.R. R.R.");
    check(1, ".B.. .... ....");
    check(2, ".... .... ...B");

    begin("background, then previous", 4, 3);
    frame(0, 0, 4, 3, 1, -1, 10, "0");
    frame(0, 0, 2, 2, 2, -1, 10, "1");
    frame(1, 1, 2, 2, 3, -1, 10, "2");
    frame(3, 0, 1, 1, 1, -1, 10, "3");
    end();
    check(3, "kkRW kkRR RRRR");
    check(1, "GGRR GGRR RRRR"); // back
    check(2, "kkRR kBBR RBBR");

    begin("frame larger than the screen", 2, 2);
    frame(0, 0, 4, 3, 1, -1, 10, "0123");
    end();
    check(0, "RG RG");

    begin("frame over the right edge", 3, 3);
    frame(0, 0, 3, 3, 1, -1, 10, "0");
    frame(2, 0, 3, 1, 1, -1, 10, "1");
    end();
    check(1, "RRG RRR RRR");

    begin("frames outside the screen", 3, 3);
    frame(0, 0, 3, 3, 2, -1, 10, "0");
    frame(2, 2, 3, 3, 2, -1, 10, "201");
    frame(5, 5, 2, 2, 2, -1, 10, "1");
    end();
    check(0, "RRR RRR RRR");
    check(1, "kkk kkk kkB");
    check(2, "kkk kkk kkk");

    begin("empty screen, one frame", 0, 0);
    frame(0, 0, 3, 2, 1, -1, 10, "012");
    end();
    check(0, "RGB RGB");

    begin("empty screen, one frame that is moved", 0, 0);
    frame(1, 1, 3, 2, 1, -1, 10, "012");
    end();
    check(0, "none");

    begin("empty screen, two frames", 0, 0);
    frame(0, 0, 3, 2, 1, -1, 10, "012");
    frame(0, 0, 3, 2, 1, -1, 10, "1");
    end();
    check(0, "none");

    begin("screen without width", 0, 2);
    frame(0, 0, 3, 2, 1, -1, 10, "0");
    end();
    check(0, "none");
}

static double number(CFDictionaryRef dictionary, CFStringRef key) {
    double value = -1;
    CFNumberRef number = dictionary ? CFDictionaryGetValue(dictionary, key) : NULL;
    if (number)
        CFNumberGetValue(number, kCFNumberDoubleType, &value);
    return value;
}

// delay: -1 for a frame without a GIF dictionary
static void checkProperties(int index, double width, double delay) {
    CFDictionaryRef all = CGImageSourceCopyPropertiesAtIndex(source, index, NULL);
    CFDictionaryRef gif = all ? CFDictionaryGetValue(all, kCGImagePropertyGIFDictionary) : NULL;
    double gotWidth = number(all, kCGImagePropertyPixelWidth), dpi = number(all, kCGImagePropertyDPIWidth);
    double gotDelay = number(gif, kCGImagePropertyGIFDelayTime);
    if (gotWidth != width || dpi != -1 || (gif != NULL) != (delay >= 0) || gotDelay != delay) {
        printf("FAIL %s, frame %d: width %g, resolution %g, delay %g\n", name, index, gotWidth, dpi, gotDelay);
        failures++;
    }
    if (all)
        CFRelease(all);
}

static void properties(void) {
    begin("properties", 4, 3);
    frame(1, 1, 2, 1, 1, -1, 50, "1");
    frame(1, 1, 2, 1, -1, -1, 0, "1");
    frame(1, 1, 2, 1, 1, -1, 0, "1");
    end();
    checkProperties(0, 4, 0.5);
    checkProperties(1, 4, -1);
    checkProperties(2, 4, 0.1);

    begin("properties with an empty screen", 0, 0);
    frame(0, 0, 3, 2, 1, -1, 50, "1");
    end();
    checkProperties(0, 3, 0.5);
}

int main(void) {
    frames();
    properties();
    if (failures == 0)
        puts("PASS: GIF canvas and properties");
    return failures != 0;
}
