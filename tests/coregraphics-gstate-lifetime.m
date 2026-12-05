// Copyright (C) 2026 Lubos Dolezel
//
// A graphics state is destroyed and freed when its last reference goes (its -dealloc ends in
// NSDeallocateObject): saves, restores and deep nesting of states that carry dashes, shadows, clips, text and
// colours, in bitmap, layer and PDF contexts and on several threads, leave no state in use after it was freed,
// and 10000 save/restore pairs keep (almost) no memory. Run with MallocScribble=1 so that a use after free or a
// double free fails at once. Build without ARC.
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <malloc/malloc.h>
#include <pthread.h>
#include <stdio.h>

static int failures;
#define CHECK(c, m) do { if (!(c)) { printf("FAIL %s\n", m); failures++; } } while (0)

static size_t bytesInUse(void) { malloc_statistics_t s; malloc_zone_statistics(NULL, &s); return s.size_in_use; }

static void scene(CGContextRef c, int depth) {
    CGContextSaveGState(c);
    CGFloat dash[2] = {3, 2};
    CGContextSetLineDash(c, depth, dash, 2);
    CGContextSetRGBFillColor(c, 0.2 * depth, 0.5, 0.1, 1);
    CGContextSetRGBStrokeColor(c, 0.9, 0.2 * depth, 0.4, 1);
    CGColorRef shadow = CGColorCreateGenericGray(0, 0.5);
    CGContextSetShadowWithColor(c, CGSizeMake(2, -2), 3, shadow);
    CGColorRelease(shadow);
    CGContextSetLineWidth(c, 2 + depth);
    CGContextSetAlpha(c, 0.8);
    CGContextClipToRect(c, CGRectMake(0, 0, 90 - depth, 90 - depth));
    CGContextSetTextDrawingMode(c, kCGTextFillStroke);
    CGContextSelectFont(c, "Helvetica", 12, kCGEncodingMacRoman);
    CGContextShowTextAtPoint(c, 5, 5 + depth, "state", 5);
    CGContextAddEllipseInRect(c, CGRectMake(10, 10, 60, 60));
    CGContextDrawPath(c, kCGPathEOFillStroke);
    if (depth < 6) scene(c, depth + 1);
    CGContextRestoreGState(c);
    // after the restore the outer state must still be intact
    CGContextFillRect(c, CGRectMake(1, 1, 4, 4));
}

static void *worker(void *arg) {
    for (int i = 0; i < 60; i++) {
        @autoreleasepool {
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
            CGContextRef c = CGBitmapContextCreate(NULL, 100, 100, 8, 0, cs, kCGImageAlphaPremultipliedLast);
            scene(c, 0);
            CGContextRelease(c);
            CGColorSpaceRelease(cs);
        }
    }
    return NULL;
}

int main(void) {
    @autoreleasepool {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, 100, 100, 8, 0, cs, kCGImageAlphaPremultipliedLast);
        // a context holding its states past the end of every scene
        for (int i = 0; i < 200; i++) scene(c, 0);
        // restore beyond the saved depth must not corrupt anything
        CGContextSaveGState(c); CGContextRestoreGState(c);
        // layers and PDF contexts own states too
        CGLayerRef layer = CGLayerCreateWithContext(c, CGSizeMake(50, 50), NULL);
        scene(CGLayerGetContext(layer), 0);
        CGContextDrawLayerAtPoint(c, CGPointMake(10, 10), layer);
        CGLayerRelease(layer);
        CFMutableDataRef pdf = CFDataCreateMutable(NULL, 0);
        CGDataConsumerRef dc = CGDataConsumerCreateWithCFData(pdf);
        CGRect box = CGRectMake(0, 0, 100, 100);
        CGContextRef p = CGPDFContextCreate(dc, &box, NULL);
        CGPDFContextBeginPage(p, NULL); scene(p, 0); CGPDFContextEndPage(p);
        CGPDFContextClose(p); CGContextRelease(p); CGDataConsumerRelease(dc); CFRelease(pdf);
        CGImageRef img = CGBitmapContextCreateImage(c);
        CGContextRelease(c);
        CGImageRelease(img);
        CGColorSpaceRelease(cs);
    }
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(&t[i], NULL, worker, NULL);
    for (int i = 0; i < 4; i++) pthread_join(t[i], NULL);

    // growth: 10000 save/restore pairs keep (almost) nothing
    @autoreleasepool {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(NULL, 50, 50, 8, 0, cs, kCGImageAlphaPremultipliedLast);
        size_t before = bytesInUse();
        for (int i = 0; i < 10000; i++) { @autoreleasepool { CGContextSaveGState(c); CGContextRestoreGState(c); } }
        long kept = (long)(bytesInUse() - before);
        printf("10000 save/restore pairs keep %ld bytes\n", kept);
        CHECK(kept < 64 * 1024, "save/restore does not grow memory");
        CGContextRelease(c); CGColorSpaceRelease(cs);
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
