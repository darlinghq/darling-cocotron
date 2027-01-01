// A bitmap rep made from a CGImage keeps its channels in place. In the default and the 32-bit big-endian
// orders the bytes of a pixel are in component order for every alpha info, straight alpha and CMYK
// included. Samples wider than 8 bits are copied as they are.
//
// The little-endian rows state what Darling does and are built with -DDARLING=1 only; they were not
// checked on a Mac, which may keep such pixels as stored.
// Build: clang -DDARLING=1 -framework AppKit appkit-bitmapimagerep-image-channel-order.m
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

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

// A rep made from a 1x1 image holding the four bytes.
static NSBitmapImageRep *repFromBytes(const unsigned char *bytes, size_t bitsPerComponent, CGColorSpaceRef space,
                                      CGBitmapInfo info) {
    CFDataRef data = CFDataCreate(NULL, bytes, 4);
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
    CGImageRef image = CGImageCreate(1, 1, bitsPerComponent, 32, 4, space, info, provider, NULL, false,
                                     kCGRenderingIntentDefault);
    CGDataProviderRelease(provider);
    CFRelease(data);
    if (image == NULL)
        return nil;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    CGImageRelease(image);
    return rep;
}

typedef struct {
    const char *name;
    CGBitmapInfo info;
    unsigned char bytes[4];
    unsigned char samples[4]; // the first `count` samples of the rep
    int count;
} Row;

int main(void) {
    @autoreleasepool {
        static const Row rows[] = {
            {"premultiplied last", kCGImageAlphaPremultipliedLast, {10, 20, 30, 128}, {10, 20, 30, 128}, 4},
            {"premultiplied first", kCGImageAlphaPremultipliedFirst, {128, 10, 20, 30}, {128, 10, 20, 30}, 4},
            {"last", kCGImageAlphaLast, {10, 20, 30, 128}, {10, 20, 30, 128}, 4},
            {"first", kCGImageAlphaFirst, {128, 10, 20, 30}, {128, 10, 20, 30}, 4},
            {"none, skip last", kCGImageAlphaNoneSkipLast, {10, 20, 30, 99}, {10, 20, 30}, 3},
#ifdef DARLING
            {"premultiplied first, little", kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little,
             {30, 20, 10, 128}, {128, 10, 20, 30}, 4},
            {"first, little", kCGImageAlphaFirst | kCGBitmapByteOrder32Little, {30, 20, 10, 128},
             {128, 10, 20, 30}, 4},
            {"none, skip first, little", kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little, {30, 20, 10, 99},
             {10, 20, 30}, 3},
            {"premultiplied first, 16 little", kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder16Little,
             {30, 20, 10, 128}, {128, 10, 20, 30}, 4},
#endif
        };
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();

        for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
            const Row *row = &rows[i];
            BOOL little = (row->info & kCGBitmapByteOrderMask) != kCGBitmapByteOrderDefault;

            // A row without byte order bits is checked in the 32-bit big-endian order as well.
            for (int big = 0; big <= (little ? 0 : 1); big++) {
                NSBitmapImageRep *rep =
                        repFromBytes(row->bytes, 8, rgb, row->info | (big ? kCGBitmapByteOrder32Big : 0));
                CHECK(rep != nil, "%s (big %d): no rep", row->name, big);
                if (rep == nil)
                    continue;
                NSUInteger pixel[5] = {0};
                [rep getPixel: pixel atX: 0 y: 0];
                for (int c = 0; c < row->count; c++)
                    CHECK(pixel[c] == row->samples[c], "%s (big %d): sample %d is %lu, expected %u", row->name, big, c,
                          (unsigned long) pixel[c], row->samples[c]);
            }
        }

        // Straight alpha is reported as such, so the colour is not divided by the alpha.
        for (int first = 0; first <= 1; first++) {
            const Row *row = &rows[first ? 3 : 2];
            NSColor *color = [repFromBytes(row->bytes, 8, rgb, row->info) colorAtX: 0 y: 0];
            CHECK(color != nil && (int) ([color redComponent] * 255 + 0.5) == 10 &&
                          (int) ([color blueComponent] * 255 + 0.5) == 30 &&
                          (int) ([color alphaComponent] * 255 + 0.5) == 128,
                  "%s: colour %s", row->name, [[color description] UTF8String]);
        }
        CGColorSpaceRelease(rgb);

        static const unsigned char cmyk[4] = {10, 20, 30, 40};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceCMYK();
        NSBitmapImageRep *rep = repFromBytes(cmyk, 8, space, kCGImageAlphaNone);
        CGColorSpaceRelease(space);
        CHECK(rep != nil && memcmp([rep bitmapData], cmyk, 4) == 0, "CMYK samples moved");

        // 16-bit samples are in the byte order of the host in a rep, and big-endian in an image without byte order
        // bits (black-box observation, macOS 10.14.4, 26.7.3 and 27.3).
        static const unsigned char gray16[4] = {1, 2, 3, 4};
#ifdef __BIG_ENDIAN__
        static const unsigned char host16[4] = {1, 2, 3, 4};
#else
        static const unsigned char host16[4] = {2, 1, 4, 3};
#endif
        space = CGColorSpaceCreateDeviceGray();
        rep = repFromBytes(gray16, 16, space, kCGImageAlphaPremultipliedLast);
        CHECK(rep != nil && memcmp([rep bitmapData], host16, 4) == 0, "16-bit gray and alpha not in host order");
        rep = repFromBytes(gray16, 16, space, kCGImageAlphaLast);
        CGColorSpaceRelease(space);
        CHECK(rep != nil && memcmp([rep bitmapData], host16, 4) == 0, "16-bit straight gray and alpha not in host order");
#ifdef DARLING
        space = CGColorSpaceCreateDeviceGray();
        rep = repFromBytes(gray16, 16, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Little);
        CHECK(rep != nil && memcmp([rep bitmapData], gray16, 4) == 0, "16-bit gray and alpha, 32 little, moved");
        rep = repFromBytes(gray16, 32, space,
                           kCGImageAlphaNone | kCGBitmapFloatComponents | kCGBitmapByteOrder32Little);
        CGColorSpaceRelease(space);
        CHECK(rep != nil && memcmp([rep bitmapData], gray16, 4) == 0, "float gray, 32 little, moved");
#endif
    }
    if (failures) {
        fprintf(stderr, "%d failure(s)\n", failures);
        return 1;
    }
    puts("PASS: bitmap reps made from images keep their channels in place");
    return 0;
}
