/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Verifies:
 *   1. CGDataProviderCopyData shares immutable CFData backing without copying
 *      (including CGBitmapContextCreateImage providers), while still copying for
 *      NSMutableData and CGDataProviderCreateWithData external buffers.
 *   2. FreeType glyph cache C hash table handles hits, subpixel offsets,
 *      antialiasing/rotation keys, uncached oversized glyphs, and full cache
 *      eviction identically to fresh rasterization without autorelease growth.
 *
 * No ARC.
 */
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#include <mach/mach_time.h>
#include <malloc/malloc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures = 0;

static void check(const char *name, BOOL ok)
{
	printf("%s %s\n", ok ? "PASS" : "FAIL", name);
	if (!ok)
		failures++;
}

static double nowMs(void)
{
	static mach_timebase_info_data_t tb;
	if (tb.denom == 0)
		mach_timebase_info(&tb);
	return (double) mach_absolute_time() * (double) tb.numer / (double) tb.denom / 1e6;
}

static int externalReleaseCount = 0;
static void releaseExternal(void *info, const void *data, size_t size)
{
	(void) info;
	externalReleaseCount++;
	memset((void *) data, 0xCC, size);
	free((void *) data);
}

static void testDataProviderZeroCopy(void)
{
	/* 1. Immutable NSData: CGDataProviderCopyData must share the exact buffer (zero copy). */
	size_t len = 1024 * 1024;
	unsigned char *raw = malloc(len);
	memset(raw, 0x5A, len);
	NSData *imm = [[NSData alloc] initWithBytes: raw length: len];
	free(raw);

	CGDataProviderRef prov = CGDataProviderCreateWithCFData((CFDataRef) imm);
	CFDataRef c1 = CGDataProviderCopyData(prov);
	CFDataRef c2 = CGDataProviderCopyData(prov);
	check("immutable-cfdata-zero-copy-same-ptr",
	      c1 != NULL && c2 != NULL &&
	      CFDataGetBytePtr(c1) == (const UInt8 *) [imm bytes] &&
	      CFDataGetBytePtr(c2) == (const UInt8 *) [imm bytes]);
	CFRelease(c1);
	CFRelease(c2);
	CGDataProviderRelease(prov);
	[imm release];

	/* 2. NSMutableData: CGDataProviderCopyData must copy so later mutation does not alter snapshot. */
	NSMutableData *mut = [[NSMutableData alloc] initWithLength: 64];
	memset([mut mutableBytes], 0x11, 64);
	prov = CGDataProviderCreateWithCFData((CFDataRef) mut);
	CFDataRef snap = CGDataProviderCopyData(prov);
	memset([mut mutableBytes], 0x22, 64);
	const UInt8 *snapBytes = CFDataGetBytePtr(snap);
	check("mutable-data-still-copies",
	      snap != NULL && snapBytes != (const UInt8 *) [mut bytes] &&
	      snapBytes[0] == 0x11 && snapBytes[63] == 0x11);
	CFRelease(snap);
	CGDataProviderRelease(prov);
	[mut release];

	/* 3. CGDataProviderCreateWithData: must copy so poisoning/freeing on release keeps snapshot intact. */
	unsigned char *ext = malloc(64);
	memset(ext, 0x77, 64);
	externalReleaseCount = 0;
	prov = CGDataProviderCreateWithData(NULL, ext, 64, releaseExternal);
	snap = CGDataProviderCopyData(prov);
	CGDataProviderRelease(prov);
	snapBytes = CFDataGetBytePtr(snap);
	check("external-data-copies-before-release",
	      externalReleaseCount == 1 && snap != NULL &&
	      snapBytes[0] == 0x77 && snapBytes[63] == 0x77);
	CFRelease(snap);

	/* 4. CGBitmapContextCreateImage: zero-copy CGDataProviderCopyData + benchmark. */
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(NULL, 1024, 1024, 8, 0, cs,
	                                         kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
	CGContextSetRGBFillColor(ctx, 0.25, 0.5, 0.75, 1.0);
	CGContextFillRect(ctx, CGRectMake(0, 0, 1024, 1024));
	CGImageRef img = CGBitmapContextCreateImage(ctx);
	CGDataProviderRef imgProv = CGImageGetDataProvider(img);
	CFDataRef d1 = CGDataProviderCopyData(imgProv);
	CFDataRef d2 = CGDataProviderCopyData(imgProv);
	check("bitmap-image-copy-data-zero-copy",
	      d1 != NULL && d2 != NULL && CFDataGetBytePtr(d1) == CFDataGetBytePtr(d2) &&
	      CFDataGetLength(d1) == 1024 * 1024 * 4);

	/* Mutating the bitmap context afterwards must not alter the snapshot image data. */
	UInt8 b0 = CFDataGetBytePtr(d1)[0];
	CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
	CGContextFillRect(ctx, CGRectMake(0, 0, 1024, 1024));
	check("bitmap-image-isolated-from-later-draws", CFDataGetBytePtr(d1)[0] == b0);
	CFRelease(d1);
	CFRelease(d2);

	double t0 = nowMs();
	for (int i = 0; i < 100; i++) {
		CFDataRef d = CGDataProviderCopyData(imgProv);
		CFRelease(d);
	}
	double copyMs = nowMs() - t0;
	printf("BENCH copy-data-100x4MB-ms=%.3f\n", copyMs);

	CGImageRelease(img);
	CGContextRelease(ctx);
	CGColorSpaceRelease(cs);
}

static unsigned long hashAlpha(CGContextRef ctx)
{
	size_t w = CGBitmapContextGetWidth(ctx);
	size_t h = CGBitmapContextGetHeight(ctx);
	size_t bpr = CGBitmapContextGetBytesPerRow(ctx);
	const unsigned char *p = CGBitmapContextGetData(ctx);
	unsigned long hash = 5381;
	for (size_t y = 0; y < h; y++)
		for (size_t x = 0; x < w; x++)
			hash = hash * 33 + p[y * bpr + x * 4 + 3];
	memset(CGBitmapContextGetData(ctx), 0, bpr * h);
	return hash;
}

static void testGlyphCache(void)
{
	CTFontRef ct = CTFontCreateWithName(CFSTR("Helvetica"), 13.0, NULL);
	CGFontRef font = ct != NULL ? CTFontCopyGraphicsFont(ct, NULL) : NULL;
	check("glyph-test-font-created", ct != NULL && font != NULL);
	if (ct == NULL || font == NULL) {
		if (font != NULL)
			CGFontRelease(font);
		if (ct != NULL)
			CFRelease(ct);
		return;
	}

	UniChar chars[94];
	CGGlyph glyphs[94];
	CGSize advances[94];
	for (int i = 0; i < 94; i++) {
		chars[i] = (UniChar) (33 + i);
		advances[i] = CGSizeMake(7.5, 0.0);
	}
	BOOL okGlyphs = CTFontGetGlyphsForCharacters(ct, chars, glyphs, 94);
	check("glyph-test-ascii-mapped", okGlyphs);

	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(NULL, 800, 48, 8, 0, cs, kCGImageAlphaPremultipliedLast);
	CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
	CGContextSetFont(ctx, font);
	CGContextSetFontSize(ctx, 13.0);
	CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
	CGContextSetAllowsFontSubpixelPositioning(ctx, true);
	CGContextSetShouldSubpixelPositionFonts(ctx, true);
	CGContextSetAllowsFontSubpixelQuantization(ctx, true);
	CGContextSetShouldSubpixelQuantizeFonts(ctx, true);

	/* Warm render + repeat render must match bit-for-bit. */
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	unsigned long h1 = hashAlpha(ctx);

	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	unsigned long h2 = hashAlpha(ctx);
	check("glyph-cache-hit-matches-miss", h1 != 0 && h1 == h2);

	/* Toggling antialiasing, rotation matrix, and subpixel offset must not collide in the C hash table. */
	CGContextSetShouldAntialias(ctx, false);
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	unsigned long hMono = hashAlpha(ctx);
	CGContextSetShouldAntialias(ctx, true);
	check("glyph-cache-separates-antialias-key", hMono != h1);

	CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 10);
	unsigned long hUpright10 = hashAlpha(ctx);

	CGContextSetTextMatrix(ctx, CGAffineTransformMakeRotation(0.25));
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 10);
	unsigned long hRot = hashAlpha(ctx);
	CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
	check("glyph-cache-separates-rotation-matrix", hRot != 0 && hRot != hUpright10);

	CGContextSetAllowsFontSubpixelPositioning(ctx, true);
	CGContextSetShouldSubpixelPositionFonts(ctx, true);
	CGContextSetAllowsFontSubpixelQuantization(ctx, true);
	CGContextSetShouldSubpixelQuantizeFonts(ctx, true);
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 1);
	unsigned long hSub0 = hashAlpha(ctx);
	CGContextSetTextPosition(ctx, 8.25, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 1);
	unsigned long hSubQuarter = hashAlpha(ctx);
	check("glyph-cache-separates-subpixel-offset", hSub0 != 0 && hSubQuarter != 0 && hSub0 != hSubQuarter);

	/* Oversized uncached glyph must not crash or corrupt existing entries. */
	CGContextSetFontSize(ctx, 1500.0);
	CGContextSetTextPosition(ctx, 0.0, 0.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 1);
	hashAlpha(ctx);

	CGContextSetFontSize(ctx, 13.0);
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	unsigned long h3 = hashAlpha(ctx);
	check("glyph-cache-intact-after-oversized-and-variants", h3 == h1);

	/* Benchmark 200 x 94 = 18,800 cached glyph draws and verify bounded heap/pool growth. */
	malloc_statistics_t stBefore, stAfter;
	malloc_zone_statistics(NULL, &stBefore);
	double t0 = nowMs();
	for (int iter = 0; iter < 200; iter++) {
		CGContextSetTextPosition(ctx, 8.0, 16.0);
		CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	}
	double glyphMs = nowMs() - t0;
	malloc_zone_statistics(NULL, &stAfter);
	size_t heapDelta = stAfter.size_in_use > stBefore.size_in_use
	                   ? (stAfter.size_in_use - stBefore.size_in_use) : 0;
	printf("BENCH glyph-cache-18800-hits-ms=%.2f heap-delta=%zu\n", glyphMs, heapDelta);
	check("glyph-cache-hits-no-autorelease-bloat", heapDelta < 64 * 1024);

	/* Exercise full cache eviction (>8192 entries) across 100 distinct sizes x 94 glyphs. */
	for (int s = 0; s < 100; s++) {
		CGContextSetFontSize(ctx, 8.0 + s * 0.25);
		CGContextSetTextPosition(ctx, 8.0, 16.0);
		CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	}
	hashAlpha(ctx);

	CGContextSetFontSize(ctx, 13.0);
	CGContextSetTextPosition(ctx, 8.0, 16.0);
	CGContextShowGlyphsWithAdvances(ctx, glyphs, advances, 94);
	unsigned long hAfterEvict = hashAlpha(ctx);
	check("glyph-cache-matches-after-full-eviction", hAfterEvict == h1);

	CGContextRelease(ctx);
	CGColorSpaceRelease(cs);
	CGFontRelease(font);
	CFRelease(ct);
}

int main(void)
{
	NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
	testDataProviderZeroCopy();
	testGlyphCache();
	[pool drain];
	printf("RESULT %s (%d failures)\n", failures == 0 ? "ALL PASS" : "FAILED", failures);
	return failures == 0 ? 0 : 1;
}
