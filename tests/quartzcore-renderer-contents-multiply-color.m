// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// CALayer.contentsMultiplyColor + CARenderer regression test:
// - setContentsMultiplyColor: guards equal colors and triggers context timer on change
// - CATexImage2DCGImage uploads 8-bit kCGImageAlphaOnly masks with padded bytesPerRow
// - _drawContentsOfLayer: modulates contents by contentsMultiplyColor and skips alpha <= 0
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface CALayer (PrivateMultiplyColor)
- (CGColorRef) contentsMultiplyColor;
- (void) setContentsMultiplyColor: (CGColorRef) color;
@end

@interface CARenderer (PrivateClear)
- (void) _setClearsToTransparent: (BOOL) value;
@end

@interface MultiplySpyContext : CALayerContext {
    int _timerCount;
}
- (int) timerCount;
- (void) resetTimerCount;
@end

@implementation MultiplySpyContext
- (void) startTimerIfNeeded {
    _timerCount++;
}
- (void) render {
}
- (void) flush {
}
- (int) timerCount {
    return _timerCount;
}
- (void) resetTimerCount {
    _timerCount = 0;
}
@end

static int failures;
#define CHECK(cond, ...) do { \
    if (!(cond)) { \
        failures++; \
        fprintf(stderr, "FAIL line %d: ", __LINE__); \
        fprintf(stderr, __VA_ARGS__); \
        fprintf(stderr, "\n"); \
    } \
} while (0)

static BOOL nearByte(unsigned char got, unsigned char expected) {
    int diff = (int) got - (int) expected;
    return diff >= -3 && diff <= 3;
}

static CGImageRef createAlphaOnlyMask(size_t width, size_t height, size_t bpr) {
    uint8_t *buf = calloc(height, bpr);
    for (size_t y = 0; y < height; y++) {
        for (size_t x = 0; x < width; x++) {
            buf[y * bpr + x] = (x < width / 2) ? 255 : 0;
        }
    }
    CGDataProviderRef dp = CGDataProviderCreateWithData(buf, buf, height * bpr,
                                                        (CGDataProviderReleaseDataCallback) free);
    CGImageRef img = CGImageCreate(width, height, 8, 8, bpr, NULL,
                                   kCGImageAlphaOnly, dp, NULL, false,
                                   kCGRenderingIntentDefault);
    CGDataProviderRelease(dp);
    return img;
}

static void renderAndSample(CARenderer *renderer, unsigned char leftPx[4], unsigned char rightPx[4]) {
    [renderer render];
    glFinish();
    glReadPixels(8, 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, leftPx);
    glReadPixels(24, 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, rightPx);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // 1. Verify setContentsMultiplyColor: triggers context timer only when color changes.
        MultiplySpyContext *spyCtx = [[MultiplySpyContext alloc] initWithFrame: CGRectMake(0, 0, 16, 16)];
        if (spyCtx != nil) {
            CALayer *spyLayer = [CALayer layer];
            [spyCtx setLayer: spyLayer];
            [spyCtx resetTimerCount];

            CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
            [spyLayer setContentsMultiplyColor: white];
            CHECK([spyCtx timerCount] == 0, "setting equal default white should not trigger timer (got %d)",
                  [spyCtx timerCount]);
            CGColorRelease(white);

            CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
            [spyLayer setContentsMultiplyColor: red];
            CHECK([spyCtx timerCount] == 1, "changing contentsMultiplyColor to red should trigger timer (got %d)",
                  [spyCtx timerCount]);

            [spyLayer setContentsMultiplyColor: red];
            CHECK([spyCtx timerCount] == 1, "re-setting identical red should not trigger timer (got %d)",
                  [spyCtx timerCount]);

            CGColorRef redCopy = CGColorCreateGenericRGB(1, 0, 0, 1);
            [spyLayer setContentsMultiplyColor: redCopy];
            CHECK([spyCtx timerCount] == 1, "setting equal CGColor copy should not trigger timer (got %d)",
                  [spyCtx timerCount]);
            CGColorRelease(redCopy);

            [spyLayer setContentsMultiplyColor: NULL];
            CHECK([spyCtx timerCount] == 2, "clearing contentsMultiplyColor to NULL should trigger timer (got %d)",
                  [spyCtx timerCount]);

            CGColorRelease(red);
            [spyCtx setLayer: nil];
            [spyCtx release];
        }

        // 2. Verify CARenderer kCGImageAlphaOnly upload and contentsMultiplyColor modulation.
        NSRect frame = NSMakeRect(0, 0, 32, 32);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                      styleMask: NSBorderlessWindowMask
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        // The read-back checks the destination alpha, so ask for it (macOS' default NSOpenGLView
        // format has an 8-bit alpha channel).
        NSOpenGLPixelFormatAttribute attrs[] = {NSOpenGLPFAColorSize, 24, NSOpenGLPFAAlphaSize, 8, 0};
        NSOpenGLPixelFormat *pixelFormat = [[[NSOpenGLPixelFormat alloc] initWithAttributes: attrs] autorelease];
        NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: frame pixelFormat: pixelFormat];
        [window setContentView: view];
        [view release];
        NSOpenGLContext *context = [view openGLContext];
        if (context == nil || [context CGLContextObj] == NULL) {
            printf("SKIP: no GL context for CARenderer test\n");
            [window release];
            return failures ? 1 : 0;
        }
        [view lockFocus];
        if (CGLGetCurrentContext() != [context CGLContextObj]) {
            printf("SKIP: could not make GL context current\n");
            [window release];
            return failures ? 1 : 0;
        }

        glViewport(0, 0, 32, 32);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 32, 0, 32, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);

        // Use padded bpr=6 for a 4x4 alpha-only mask (left half 255, right half 0).
        CGImageRef alphaMask = createAlphaOnlyMask(4, 4, 6);
        CALayer *root = [CALayer layer];
        root.anchorPoint = CGPointZero;
        root.position = CGPointZero;
        root.bounds = CGRectMake(0, 0, 32, 32);
        root.minificationFilter = kCAFilterNearest;
        root.magnificationFilter = kCAFilterNearest;
        root.contents = (id) alphaMask;
        CGImageRelease(alphaMask);

        CARenderer *renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj] options: nil];
        [renderer _setClearsToTransparent: YES];
        renderer.bounds = CGRectMake(0, 0, 32, 32);
        renderer.layer = root;

        unsigned char leftPx[4], rightPx[4];

        // Red tint at full opacity.
        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        [root setContentsMultiplyColor: red];
        CGColorRelease(red);
        renderAndSample(renderer, leftPx, rightPx);
        CHECK(nearByte(leftPx[0], 255) && nearByte(leftPx[1], 0) && nearByte(leftPx[2], 0) && nearByte(leftPx[3], 255),
              "red tint left=(%u,%u,%u,%u) expected (255,0,0,255)", leftPx[0], leftPx[1], leftPx[2], leftPx[3]);
        CHECK(nearByte(rightPx[0], 0) && nearByte(rightPx[1], 0) && nearByte(rightPx[2], 0) && nearByte(rightPx[3], 0),
              "red tint right=(%u,%u,%u,%u) expected (0,0,0,0)", rightPx[0], rightPx[1], rightPx[2], rightPx[3]);

        // Semi-transparent green tint: premultiplied (0, 128, 0, 128).
        CGColorRef halfGreen = CGColorCreateGenericRGB(0, 1, 0, 0.5);
        [root setContentsMultiplyColor: halfGreen];
        CGColorRelease(halfGreen);
        renderAndSample(renderer, leftPx, rightPx);
        CHECK(nearByte(leftPx[0], 0) && nearByte(leftPx[1], 128) && nearByte(leftPx[2], 0) && nearByte(leftPx[3], 128),
              "half green tint left=(%u,%u,%u,%u) expected (0,128,0,128)", leftPx[0], leftPx[1], leftPx[2], leftPx[3]);
        CHECK(nearByte(rightPx[3], 0), "half green right alpha=%u expected 0", rightPx[3]);

        // Zero-alpha multiply color must skip drawing completely.
        CGColorRef clear = CGColorCreateGenericRGB(1, 1, 1, 0);
        [root setContentsMultiplyColor: clear];
        CGColorRelease(clear);
        renderAndSample(renderer, leftPx, rightPx);
        CHECK(nearByte(leftPx[0], 0) && nearByte(leftPx[1], 0) && nearByte(leftPx[2], 0) && nearByte(leftPx[3], 0),
              "zero-alpha multiply left=(%u,%u,%u,%u) expected (0,0,0,0)", leftPx[0], leftPx[1], leftPx[2], leftPx[3]);

        // NULL multiply color falls back to opacity modulation (white * opacity).
        [root setContentsMultiplyColor: NULL];
        root.opacity = 0.5f;
        renderAndSample(renderer, leftPx, rightPx);
        CHECK(nearByte(leftPx[0], 128) && nearByte(leftPx[1], 128) && nearByte(leftPx[2], 128) && nearByte(leftPx[3], 128),
              "NULL multiply color at opacity 0.5 left=(%u,%u,%u,%u) expected (128,128,128,128)",
              leftPx[0], leftPx[1], leftPx[2], leftPx[3]);

        GLenum error = glGetError();
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];

        CHECK(error == GL_NO_ERROR, "unexpected GL error %u", error);
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
