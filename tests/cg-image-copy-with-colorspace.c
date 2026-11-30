// Copyright (C) 2026 Darling Developers
// SPDX-License-Identifier: MIT
// CGImageCreateCopyWithColorSpace.
//
// Documented contract (CGImage reference): the copy has the same pixels and size as the original, tagged with the
// new colour space, whose number of components must match the original's; otherwise the result is NULL. Nothing is
// converted, so drawing the copy of an RGB image into an RGB bitmap gives the same pixels as the original.
//
// Build (macOS or Darling): clang -o t cg-image-copy-with-colorspace.c -framework CoreGraphics -framework CoreFoundation
#include <CoreGraphics/CoreGraphics.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

static void firstPixel(CGImageRef image, CGColorSpaceRef space, uint8_t out[4])
{
	CGContextRef context = CGBitmapContextCreate(out, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
	memset(out, 0, 4);
	CGContextDrawImage(context, CGRectMake(0, 0, 4, 4), image);
	CGContextRelease(context);
}

int main(void)
{
	uint8_t pixels[4 * 4 * 4];
	for (int i = 0; i < 16; i++) { pixels[i * 4] = 200; pixels[i * 4 + 1] = 100; pixels[i * 4 + 2] = 50; pixels[i * 4 + 3] = 255; }
	CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
	CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, pixels, sizeof(pixels), NULL);
	CGImageRef image = CGImageCreate(4, 4, 8, 32, 16, rgb, kCGImageAlphaPremultipliedLast, provider, NULL, false, kCGRenderingIntentDefault);
	CHECK(image != NULL);

	CGColorSpaceRef other = CGColorSpaceCreateDeviceRGB();
	CGImageRef copy = CGImageCreateCopyWithColorSpace(image, other);
	CHECK(copy != NULL);
	if (copy != NULL) {
		CHECK(CGImageGetWidth(copy) == 4 && CGImageGetHeight(copy) == 4 && CGImageGetBitsPerPixel(copy) == 32);
		CHECK(CGImageGetColorSpace(copy) != NULL && CGColorSpaceGetModel(CGImageGetColorSpace(copy)) == kCGColorSpaceModelRGB);
		uint8_t a[4], b[4];
		firstPixel(image, rgb, a);
		firstPixel(copy, rgb, b);
		CHECK(memcmp(a, b, 4) == 0 && a[0] == 200 && a[1] == 100 && a[2] == 50);
		CGImageRelease(copy);
	}

	CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
	CHECK(CGImageCreateCopyWithColorSpace(image, gray) == NULL); // one component against three
	CHECK(CGImageCreateCopyWithColorSpace(image, NULL) == NULL);

	CGColorSpaceRelease(gray);
	CGColorSpaceRelease(other);
	CGImageRelease(image);
	CGDataProviderRelease(provider);
	CGColorSpaceRelease(rgb);
	printf(failures ? "FAILED\n" : "OK\n");
	return failures ? 1 : 0;
}
