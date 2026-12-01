// Copyright (C) 2026 Lubos Dolezel
//
// CGImageCreateWithJPEGDataProvider decodes a JPEG: the image has the size of the JPEG, drawn it shows the colours of
// the file (JPEG is lossy: each channel within a few levels), a JPEG whose data is not a JPEG gives NULL. The JPEG is
// made in the test from four colour bars with CGImageDestination. Written from the documented contract; not run on
// macOS. Build: clang -framework CoreGraphics -framework ImageIO -framework Foundation (no ARC).
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <stdio.h>
#include <stdlib.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

enum { kWidth = 64, kHeight = 32 };
static const unsigned char kBars[4][3] = { { 220, 30, 30 }, { 30, 200, 40 }, { 30, 40, 220 }, { 230, 230, 40 } };

static CGContextRef newContext(void)
{
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, kWidth, kHeight, 8, 0, space, kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(space);
    return ctx;
}

int main(void)
{
    @autoreleasepool {
        CGContextRef source = newContext();
        for (int i = 0; i < 4; i++) {
            CGContextSetRGBFillColor(source, kBars[i][0] / 255.0, kBars[i][1] / 255.0, kBars[i][2] / 255.0, 1);
            CGContextFillRect(source, CGRectMake(i * kWidth / 4, 0, kWidth / 4, kHeight));
        }
        CGImageRef bars = CGBitmapContextCreateImage(source);
        NSMutableData *jpeg = [NSMutableData data];
        CGImageDestinationRef destination = CGImageDestinationCreateWithData((CFMutableDataRef)jpeg, CFSTR("public.jpeg"), 1, NULL);
        CGImageDestinationAddImage(destination, bars, (CFDictionaryRef)@{ (id)kCGImageDestinationLossyCompressionQuality: @1.0 });
        CHECK(CGImageDestinationFinalize(destination) && [jpeg length] > 2);
        CFRelease(destination);
        CGImageRelease(bars);
        CGContextRelease(source);

        CGDataProviderRef provider = CGDataProviderCreateWithCFData((CFDataRef)jpeg);
        CGImageRef image = CGImageCreateWithJPEGDataProvider(provider, NULL, true, kCGRenderingIntentDefault);
        CHECK(image != NULL);
        if (image != NULL) {
            CHECK(CGImageGetWidth(image) == kWidth && CGImageGetHeight(image) == kHeight);
            CGContextRef ctx = newContext();
            CGContextDrawImage(ctx, CGRectMake(0, 0, kWidth, kHeight), image);
            const unsigned char *pixels = CGBitmapContextGetData(ctx);
            size_t row = CGBitmapContextGetBytesPerRow(ctx);
            for (int i = 0; i < 4; i++) {
                const unsigned char *p = pixels + (kHeight / 2) * row + (i * kWidth / 4 + kWidth / 8) * 4;
                CHECK(abs(p[0] - kBars[i][0]) <= 12 && abs(p[1] - kBars[i][1]) <= 12 && abs(p[2] - kBars[i][2]) <= 12);
            }
            CGContextRelease(ctx);
            CGImageRelease(image);
        }
        CGDataProviderRelease(provider);

        NSData *text = [@"not a jpeg, only text" dataUsingEncoding:NSUTF8StringEncoding];
        CGDataProviderRef bad = CGDataProviderCreateWithCFData((CFDataRef)text);
        CGImageRef none = CGImageCreateWithJPEGDataProvider(bad, NULL, true, kCGRenderingIntentDefault);
        CHECK(none == NULL);
        if (none != NULL)
            CGImageRelease(none);
        CGDataProviderRelease(bad);
    }
    if (failures) {
        printf("FAILED\n");
        return 1;
    }
    printf("OK\n");
    return 0;
}
