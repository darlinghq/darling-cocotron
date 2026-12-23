// Copyright (C) 2026 Lubos Dolezel
//
// Documented: -[NSBitmapImageRep initWithCIImage:] makes a rep of the Core Image object's picture,
// so its pixel size and colors are the ones of the image. The source images here are made from a
// CGImage, with the pixels in R,G,B,A order and in B,G,R,A (32-bit little-endian, alpha first).
// Apple documents an exception for an image whose extent is not finite; macOS 10.14.4 and 26.7.3 raise
// NSInternalInconsistencyException for +emptyImage and for a nil image.
//
// The test needs no display. Build: clang -framework AppKit -framework QuartzCore
// appkit-bitmapimagerep-init-ciimage.m
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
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

// A 4x2 opaque picture, orange with a blue block in the top left 2x1 pixels, so that a swap of the
// channels or a flip of either axis shows.
static CIImage *makeImage(CGBitmapInfo info) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 4, 2, 8, 0, space, info);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(context, 1.0, 0.5, 0.0, 1.0);
    CGContextFillRect(context, CGRectMake(0, 0, 4, 2));
    CGContextSetRGBFillColor(context, 0.0, 0.25, 1.0, 1.0);
    CGContextFillRect(context, CGRectMake(0, 1, 2, 1));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CIImage *result = [CIImage imageWithCGImage: image];
    CGImageRelease(image);
    return result;
}

// The limits are wide, for the colour conversion of a wide gamut display.
static void checkColors(NSBitmapImageRep *rep, const char *name) {
    for (int y = 0; y < 2; y++)
        for (int x = 0; x < 4; x++) {
            NSColor *color = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
            CGFloat r = [color redComponent], g = [color greenComponent], b = [color blueComponent];
            BOOL blue = x < 2 && y == 0;
            BOOL matches = blue ? r < 0.3 && g > 0.1 && g < 0.45 && b > 0.8
                                : r > 0.8 && g > 0.35 && g < 0.7 && b < 0.35;
            CHECK(color != nil && matches, "%s: color at %d,%d is %s", name, x, y, [[color description] UTF8String]);
        }
}

static void checkRep(CGBitmapInfo info, const char *name) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCIImage: makeImage(info)];
    CHECK(rep != nil, "%s: no rep", name);
    if (rep == nil)
        return;
    CHECK([rep pixelsWide] == 4 && [rep pixelsHigh] == 2, "%s: %ld x %ld pixels", name, (long) [rep pixelsWide],
          (long) [rep pixelsHigh]);
    CHECK([rep size].width == 4 && [rep size].height == 2, "%s: size", name);
    CHECK([rep CGImage] != NULL, "%s: no CGImage", name);
    checkColors(rep, name);

    NSData *png = [rep representationUsingType: NSBitmapImageFileTypePNG properties: [NSDictionary dictionary]];
    NSBitmapImageRep *decoded = png != nil ? [[NSBitmapImageRep alloc] initWithData: png] : nil;
    CHECK(decoded != nil && [decoded pixelsWide] == 4 && [decoded pixelsHigh] == 2, "%s: PNG", name);
    if (decoded != nil)
        checkColors(decoded, name);
    [decoded release];
    [rep release];
}

int main(void) {
    @autoreleasepool {
        checkRep(kCGImageAlphaPremultipliedLast, "RGBA");
        checkRep(kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, "BGRA");

        CIImage *images[] = { nil, [CIImage emptyImage] };
        for (int i = 0; i < 2; i++) {
            NSString *raised = nil;
            @try {
                [[[NSBitmapImageRep alloc] initWithCIImage: images[i]] autorelease];
            } @catch (NSException *exception) {
                raised = [exception name];
            }
            CHECK([raised isEqualToString: NSInternalInconsistencyException], "%s image raised %s", i ? "empty" : "nil",
                  raised ? [raised UTF8String] : "nothing");
        }
    }
    if (failures == 0)
        printf("OK\n");
    return failures != 0;
}
