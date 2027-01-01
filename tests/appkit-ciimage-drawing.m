// Copyright (C) 2026 Lubos Dolezel
//
// AppKit's drawing of a CIImage and NSCIImageRep. drawAtPoint: and drawInRect: take their source rect in the image's
// own coordinates. The values were observed through the public API on macOS 27 and 10.14.4.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

#define CHECK(condition, ...) \
    do { \
        if (!(condition)) { \
            printf("FAIL line %d: ", __LINE__); \
            printf(__VA_ARGS__); \
            printf("\n"); \
            failures++; \
        } \
    } while (0)

static unsigned char pixels[16 * 16 * 4];

static int alpha(int x, int y)
{
    return pixels[(15 - y) * 64 + x * 4 + 3];
}

int main(void)
{
    @autoreleasepool {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef bitmap = CGBitmapContextCreate(pixels, 16, 16, 8, 64, space, kCGImageAlphaPremultipliedLast);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithGraphicsPort: bitmap flipped: NO]];

        CIImage *red = [CIImage imageWithColor: [CIColor colorWithRed: 1 green: 0 blue: 0 alpha: 1]];
        CIImage *crop = [red imageByCroppingToRect: CGRectMake(2, 3, 4, 5)];

        [crop drawAtPoint: NSMakePoint(8, 8) fromRect: NSMakeRect(2, 3, 4, 5) operation: NSCompositeSourceOver
                 fraction: 1];
        CHECK(alpha(8, 8) == 255 && alpha(11, 12) == 255 && pixels[(15 - 8) * 64 + 8 * 4] == 255, "not drawn");
        CHECK(alpha(7, 8) == 0 && alpha(12, 12) == 0 && alpha(8, 13) == 0 && alpha(8, 7) == 0, "drawn too far");

        memset(pixels, 0, sizeof(pixels));
        [red drawInRect: NSMakeRect(0, 0, 4, 4) fromRect: NSMakeRect(0, 0, 4, 4) operation: NSCompositeCopy
               fraction: 0.5];
        CHECK(alpha(1, 1) >= 127 && alpha(1, 1) <= 128, "fraction gave %d", alpha(1, 1));
        CHECK(alpha(5, 5) == 0, "drawn outside the rect");

        NSCIImageRep *rep = [NSCIImageRep imageRepWithCIImage: crop];
        CHECK([rep CIImage] == crop, "the representation's image");
        CHECK(NSEqualSizes([rep size], NSMakeSize(4, 5)), "size %g %g", [rep size].width, [rep size].height);
        CHECK([rep pixelsWide] == 4 && [rep pixelsHigh] == 5, "pixels %ld %ld", (long)[rep pixelsWide],
            (long)[rep pixelsHigh]);
        CHECK(![rep isOpaque] && ![rep hasAlpha] && [rep bitsPerSample] == 0, "opaque, alpha or bits");
        CHECK([[rep colorSpaceName] isEqual: NSCalibratedRGBColorSpace], "color space %s",
            [[rep colorSpaceName] UTF8String]);

        memset(pixels, 0, sizeof(pixels));
        CHECK([rep drawAtPoint: NSMakePoint(1, 1)], "the representation does not draw");
        CHECK(alpha(1, 1) == 255 && alpha(4, 5) == 255 && alpha(5, 5) == 0, "representation drawn %d %d %d",
            alpha(1, 1), alpha(4, 5), alpha(5, 5));

        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(4, 5)] autorelease];
        [image addRepresentation: rep];
        memset(pixels, 0, sizeof(pixels));
        [image drawInRect: NSMakeRect(0, 0, 8, 10) fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1];
        CHECK(alpha(7, 9) == 255 && alpha(8, 9) == 0, "an NSImage of the representation");

        [NSGraphicsContext restoreGraphicsState];
        CGContextRelease(bitmap);
        CGColorSpaceRelease(space);
    }
    printf(failures ? "FAILED: %d\n" : "PASS\n", failures);
    return failures != 0;
}
