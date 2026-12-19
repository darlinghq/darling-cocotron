// Copyright (C) 2026 Lubos Dolezel
//
// A CAShapeLayer is not clipped to its bounds: its path is drawn wherever it
// lies in the layer's coordinates, also when the layer's bounds are empty or
// smaller than the path. Only masksToBounds clips it. The frame is cleared to
// mid grey so that "nothing drawn" differs from the default black fill.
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
        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        CGPathRef line = horizontalLine(20);
        layer.path = line;
        layer.fillColor = NULL;
        layer.strokeColor = blue;
        layer.lineWidth = 4;

        // The layer's bounds are empty by default; the stroke still shows.
        CHECK(CGRectIsEmpty(layer.bounds), "bounds are empty by default");
        render();
        CHECK(isBlue(20, 20) && isBlue(20, 19) && isBlue(20, 21), "stroke with empty bounds");
        CHECK(isClear(20, 15) && isClear(20, 25), "nothing beside the stroke");

        // Bounds smaller than the path do not clip it either.
        layer.bounds = CGRectMake(0, 0, 40, 1);
        render();
        CHECK(isBlue(20, 20) && isBlue(35, 20), "stroke outside the bounds");

        // A bounds origin shifts the layer's coordinate system: the path lies
        // 10 units above where it would be without the origin.
        layer.bounds = CGRectMake(0, 10, 1, 1);
        render();
        CHECK(isBlue(20, 10) && isClear(20, 20), "stroke follows the bounds origin");
        layer.bounds = CGRectZero;

        // A filled shape beside the layer's position.
        CGMutablePathRef square = CGPathCreateMutable();
        CGPathAddRect(square, NULL, CGRectMake(12, 12, 16, 16));
        layer.path = square;
        layer.strokeColor = NULL;
        layer.fillColor = red;
        render();
        CHECK(isRed(20, 20) && isClear(5, 5), "fill with empty bounds");

        // masksToBounds still clips to the bounds.
        layer.bounds = CGRectMake(0, 0, 20, 20);
        layer.masksToBounds = YES;
        render();
        CHECK(isRed(15, 15) && isClear(25, 25), "masksToBounds clips the path");
        layer.masksToBounds = NO;
        render();
        CHECK(isRed(25, 25), "without masksToBounds the path is not clipped");

        // A moved path is drawn again at its new place.
        layer.bounds = CGRectZero;
        CGPathRelease(line);
        line = horizontalLine(30);
        layer.path = line;
        layer.fillColor = NULL;
        layer.strokeColor = blue;
        render();
        CHECK(isBlue(20, 30) && isClear(20, 20), "new path");

        CHECK(glGetError() == GL_NO_ERROR, "GL error");
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];
        CGColorRelease(red);
        CGColorRelease(blue);
        CGPathRelease(square);
        CGPathRelease(line);
        if (failures == 0) puts("PASS: CAShapeLayer is not clipped to its bounds");
        return failures != 0;
    }
}
