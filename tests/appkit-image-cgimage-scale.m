// Copyright (C) 2026 Darling contributors
//
// -[NSImage CGImageForProposedRect:context:hints:] gives an image with the pixels that the rect covers in the context, or after the
// transform of NSImageHintCTM, which goes first. The rect itself is in points. Passes on macOS 26.7.3.
// Build: clang -fno-objc-arc -framework AppKit -framework CoreGraphics -framework Foundation

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// Half a point of black at each whole point of 20
static NSImage *lines(void) {
    return [NSImage imageWithSize: NSMakeSize(20, 20)
                          flipped: NO
                   drawingHandler: ^BOOL(NSRect rect) {
        [[NSColor blackColor] set];
        for (int i = 0; i < 20; i++)
            NSRectFill(NSMakeRect(i, 0, 0.5, 20));
        return YES;
    }];
}

static NSDictionary *scaled(CGFloat x, CGFloat y) {
    NSAffineTransform *transform = [NSAffineTransform transform];
    [transform scaleXBy: x yBy: y];
    return [NSDictionary dictionaryWithObject: transform forKey: NSImageHintCTM];
}

static NSGraphicsContext *contextWithScale(CGFloat scale) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 80, 80, 8, 320, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    CGContextScaleCTM(context, scale, scale);
    NSGraphicsContext *result = [NSGraphicsContext graphicsContextWithGraphicsPort: context flipped: NO];
    CGContextRelease(context);
    return result;
}

static CGImageRef imageFor(const char *what, NSImage *image, NSRect rect, NSGraphicsContext *context, NSDictionary *hints,
                           size_t wide, size_t high) {
    NSRect after = rect;
    CGImageRef result = [image CGImageForProposedRect: &after context: context hints: hints];
    size_t width = result ? CGImageGetWidth(result) : 0, height = result ? CGImageGetHeight(result) : 0;
    if (width != wide || height != high || !NSEqualRects(after, rect)) {
        printf("FAIL: %s: %zux%zu instead of %zux%zu, rect %g %g %g %g\n", what, width, height, wide, high, after.origin.x, after.origin.y,
               after.size.width, after.size.height);
        failures++;
    }
    return result;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSImage *image = lines();
    NSRect rect = NSMakeRect(0, 0, 20, 20);

    imageFor("hint 1", image, rect, nil, scaled(1, 1), 20, 20);
    CGImageRef twice = imageFor("hint 2", image, rect, nil, scaled(2, 2), 40, 40);
    imageFor("hint 3", image, rect, nil, scaled(3, 3), 60, 60);
    imageFor("hint 1.5", image, rect, nil, scaled(1.5, 1.5), 30, 30);
    imageFor("a hint that flips", image, rect, nil, scaled(2, -2), 40, 40);
    imageFor("context with scale 2", image, rect, contextWithScale(2), nil, 40, 40);
    imageFor("context with scale 1", image, rect, contextWithScale(1), nil, 20, 20);
    imageFor("the hint goes before the context", image, rect, contextWithScale(2), scaled(1, 1), 20, 20);
    imageFor("the hint goes before the context, larger", image, rect, contextWithScale(1), scaled(2, 2), 40, 40);
    imageFor("a larger rect", image, NSMakeRect(3, 4, 30, 30), nil, scaled(2, 2), 60, 60);
    imageFor("a part of a pixel", image, NSMakeRect(0, 0, 20.3, 20.3), nil, scaled(2, 2), 41, 41);

    // The drawing is as fine as the pixels: every second one is black.
    if (twice != NULL && CGImageGetWidth(twice) == 40) {
        unsigned char pixels[40 * 40 * 4] = {0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixels, 40, 40, 8, 160, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(context, CGRectMake(0, 0, 40, 40), twice);
        for (int x = 0; x < 40; x++) {
            int alpha = pixels[20 * 160 + x * 4 + 3];
            if (x % 2 == 0 ? alpha < 200 : alpha > 55) {
                printf("FAIL: alpha %d in column %d\n", alpha, x);
                failures++;
                break;
            }
        }
        CGContextRelease(context);
        CGColorSpaceRelease(space);
    }

    // Of two bitmaps the scale chooses one.
    NSImage *bitmaps = [[[NSImage alloc] initWithSize: NSMakeSize(20, 20)] autorelease];
    for (int scale = 1; scale <= 2; scale++) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(NULL, 20 * scale, 20 * scale, 8, 80 * scale, space,
                                                     (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        CGContextSetRGBFillColor(context, scale == 1, scale == 2, 0, 1);
        CGContextFillRect(context, CGRectMake(0, 0, 40, 40));
        CGImageRef picture = CGBitmapContextCreateImage(context);
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: picture] autorelease];
        [rep setSize: NSMakeSize(20, 20)];
        [bitmaps addRepresentation: rep];
        CGImageRelease(picture);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
    }
    for (int scale = 1; scale <= 2; scale++) {
        CGImageRef chosen = imageFor(scale == 1 ? "two bitmaps, hint 1" : "two bitmaps, hint 2", bitmaps, rect, nil, scaled(scale, scale),
                                  20 * scale, 20 * scale);
        unsigned char pixel[4] = {0};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        if (chosen != NULL)
            CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), chosen);
        CGContextRelease(context);
        CGColorSpaceRelease(space);
        if ((pixel[0] > 200) != (scale == 1) || (pixel[1] > 200) != (scale == 2)) {
            printf("FAIL: scale %d shows %d %d %d\n", scale, pixel[0], pixel[1], pixel[2]);
            failures++;
        }
    }

    printf("%s\n", failures ? "FAIL" : "PASS");
    [pool drain];
    return failures != 0;
}
