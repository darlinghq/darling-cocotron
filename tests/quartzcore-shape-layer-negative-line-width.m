// Copyright (C) 2026 Lubos Dolezel
//
// QUIRK test: a CAShapeLayer with a negative lineWidth strokes its path like a width of 1
// (also when the layer has no content yet, so the stroke is part of the layer's extent), and
// a width of 0 strokes nothing. Not documented; observed on macOS 26.7.3 with CGContext
// and CAShapeLayer rendering (widths -2, -1 and -0.5 gave the pixels of width 1).
// The frame is cleared to mid grey so that "nothing drawn" differs from the default black.
// Needs a GL-capable backend (X11 on Xvfb).
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

#define W 40
#define H 40

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static unsigned char pixels[W * H * 4];
static CARenderer *renderer;

static void render(void) {
    glClearColor(0.5, 0.5, 0.5, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer render];
    glFinish();
    glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static BOOL near(unsigned char v, int want) { return abs((int) v - want) < 30; }
// Pixel in layer coordinates (y up) of the root layer.
static BOOL isColor(int x, int y, int r, int g, int b) {
    const unsigned char *p = pixels + (y * W + x) * 4;
    return near(p[0], r) && near(p[1], g) && near(p[2], b);
}
static BOOL isBlue(int x, int y) { return isColor(x, y, 0, 0, 255); }
static BOOL isRed(int x, int y) { return isColor(x, y, 255, 0, 0); }
static BOOL isClear(int x, int y) { return isColor(x, y, 128, 128, 128); }

static CGPathRef horizontalLine(CGFloat y) {
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, 2, y);
    CGPathAddLineToPoint(p, NULL, 38, y);
    return p;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(0, 0, W, H);
        NSWindow *window = [[NSWindow alloc] initWithContentRect: frame
                                                      styleMask: NSBorderlessWindowMask
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
        NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: frame];
        [window setContentView: view];
        [view release];
        NSOpenGLContext *context = [view openGLContext];
        if (context == nil || [context CGLContextObj] == NULL)
            return 2;
        [view lockFocus];
        if (CGLGetCurrentContext() != [context CGLContextObj])
            return 3;
        glViewport(0, 0, W, H);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, W, 0, H, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glPixelStorei(GL_PACK_ALIGNMENT, 1);

        CALayer *root = [CALayer layer];
        root.anchorPoint = CGPointZero;
        root.position = CGPointZero;
        root.bounds = CGRectMake(0, 0, W, H);
        CGColorRef gray = CGColorCreateGenericRGB(0.5, 0.5, 0.5, 1);
        root.backgroundColor = gray;
        CGColorRelease(gray);

        CAShapeLayer *layer = [CAShapeLayer layer];
        layer.anchorPoint = CGPointZero;
        layer.position = CGPointZero;
        [root addSublayer: layer];
        renderer = [CARenderer rendererWithCGLContext: [context CGLContextObj] options: nil];
        renderer.bounds = CGRectMake(0, 0, W, H);
        renderer.layer = root;

        CGColorRef blue = CGColorCreateGenericRGB(0, 0, 1, 1);
        // A horizontal line on a pixel boundary, as a guide line of an editor is.
        CGPathRef line = horizontalLine(20);
        layer.path = line;
        layer.fillColor = NULL;
        layer.strokeColor = blue;

        layer.lineWidth = 2;
        render();
        CHECK(isBlue(20, 20) && isBlue(20, 19), "width 2 strokes");

        layer.lineWidth = 1;
        render();
        int clearOne = 0;
        for (int y = 0; y < H; y++) clearOne += isClear(20, y);
        CHECK(clearOne == H - 2, "width 1 touches two pixel rows (%d clear)", clearOne);

        static const CGFloat negatives[] = {-0.5, -1, -2};
        for (int i = 0; i < 3; i++) {
            layer.lineWidth = negatives[i];
            render();
            int clear = 0;
            for (int y = 0; y < H; y++) clear += isClear(20, y);
            CHECK(clear == clearOne, "width %g strokes like width 1 (%d clear in the column, expected %d)", negatives[i], clear, clearOne);
        }

        layer.lineWidth = 0;
        render();
        CHECK(isClear(20, 20) && isClear(20, 19), "width 0 strokes nothing");

        CHECK(glGetError() == GL_NO_ERROR, "GL error");
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];
        CGColorRelease(blue);
        CGPathRelease(line);
        if (failures == 0) puts("PASS: a negative lineWidth strokes like a width of 1");
        return failures != 0;
    }
}
