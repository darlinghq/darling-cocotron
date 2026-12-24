// Copyright (C) 2026 Lubos Dolezel
//
// CALayer.contentsSwizzle "AAAA" with contentsMultiplyColor, drawn by CARenderer: the contents are a mask,
// their alpha filled with the multiply colour whatever their own colours are (what draws a template image).
// "RGBA", the default, multiplies the contents' colours. Expected values are those of macOS 27.3 (arm64).
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface CALayer (PrivateContentsTint)
- (void) setContentsMultiplyColor: (CGColorRef) color;
- (void) setContentsSwizzle: (NSString *) swizzle;
@end

@interface CARenderer (PrivateClear)
- (void) _setClearsToTransparent: (BOOL) value;
@end

static int failures;

static void checkPixel(NSOpenGLContext *context, CARenderer *renderer, const char *label, int x, int r, int g, int b, int a) {
    unsigned char p[4];
    // Property changes reach the renderer when their transaction is committed.
    [CATransaction flush];
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    [context makeCurrentContext];
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([renderer respondsToSelector: @selector(addUpdateRect:)])
        [renderer addUpdateRect: renderer.bounds];
    [renderer render];
    [renderer endFrame];
    glFinish();
    glReadPixels(x, 16, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, p);
    BOOL ok = abs(p[0] - r) <= 3 && abs(p[1] - g) <= 3 && abs(p[2] - b) <= 3 && abs(p[3] - a) <= 3;
    printf("%s %s: (%u, %u, %u, %u), expected (%d, %d, %d, %d)\n", ok ? "ok:" : "FAIL:", label, p[0], p[1], p[2], p[3],
           r, g, b, a);
    if (!ok)
        failures++;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, 32, 32);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame styleMask: NSBorderlessWindowMask
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSOpenGLPixelFormatAttribute attrs[] = {NSOpenGLPFAColorSize, 24, NSOpenGLPFAAlphaSize, 8, 0};
        NSOpenGLPixelFormat *format = [[[NSOpenGLPixelFormat alloc] initWithAttributes: attrs] autorelease];
        NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: frame pixelFormat: format];
        [view setWantsBestResolutionOpenGLSurface: NO];
        [window setContentView: view];
        NSOpenGLContext *context = [view openGLContext];
        [window orderFront: nil];
        [context makeCurrentContext];
        if (context == nil || CGLGetCurrentContext() != [context CGLContextObj]) {
            printf("SKIP: no GL context for CARenderer test\n");
            return 0;
        }
        glViewport(0, 0, 32, 32);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 32, 0, 32, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();

        // Premultiplied RGBA, 4 x 4: opaque red, half transparent red, then clear.
        static uint8_t bytes[4 * 4 * 4];
        for (int y = 0; y < 4; y++) {
            memcpy(&bytes[y * 16], (uint8_t[]) {255, 0, 0, 255}, 4);
            memcpy(&bytes[y * 16 + 4], (uint8_t[]) {128, 0, 0, 128}, 4);
        }
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGDataProviderRef data = CGDataProviderCreateWithData(NULL, bytes, sizeof(bytes), NULL);
        CGImageRef image = CGImageCreate(4, 4, 8, 32, 16, space, kCGImageAlphaPremultipliedLast, data, NULL, false,
                                         kCGRenderingIntentDefault);
        // The values are read at once, so the changes are not to be animated.
        CALayer *layer = [CALayer layer];
        layer.actions = @{@"contentsMultiplyColor": [NSNull null], @"contentsSwizzle": [NSNull null]};
        layer.anchorPoint = CGPointZero;
        layer.bounds = CGRectMake(0, 0, 32, 32);
        layer.minificationFilter = kCAFilterNearest;
        layer.magnificationFilter = kCAFilterNearest;
        layer.contents = (id) image;
        CGImageRelease(image);
        CGDataProviderRelease(data);
        CGColorSpaceRelease(space);

        CARenderer *renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj] options: nil];
        // Darling's renderer clears its drawable; elsewhere checkPixel() does.
        if ([renderer respondsToSelector: @selector(_setClearsToTransparent:)])
            [renderer _setClearsToTransparent: YES];
        renderer.bounds = CGRectMake(0, 0, 32, 32);
        renderer.layer = layer;

        CGColorSpaceRef device = CGColorSpaceCreateDeviceRGB();
        CGColorRef teal = CGColorCreate(device, (CGFloat[]) {0, 0.5, 0.5, 1});
        [layer setContentsMultiplyColor: teal];
        CGColorRelease(teal);
        checkPixel(context, renderer, "multiplied red", 4, 0, 0, 0, 255);
        [layer setContentsSwizzle: @"AAAA"];
        checkPixel(context, renderer, "mask of an opaque pixel", 4, 0, 128, 128, 255);
        checkPixel(context, renderer, "mask of a half transparent pixel", 12, 0, 64, 64, 128);
        checkPixel(context, renderer, "mask of a clear pixel", 20, 0, 0, 0, 0);
        CGColorRef white = CGColorCreate(device, (CGFloat[]) {1, 1, 1, 1});
        [layer setContentsMultiplyColor: white];
        CGColorRelease(white);
        CGColorSpaceRelease(device);
        checkPixel(context, renderer, "mask with a white colour is white", 4, 255, 255, 255, 255);
        [layer setContentsSwizzle: @"RGBA"];
        checkPixel(context, renderer, "RGBA again", 4, 255, 0, 0, 255);

        [NSOpenGLContext clearCurrentContext];
    }
    printf(failures ? "FAILED\n" : "PASSED\n");
    return failures != 0;
}
