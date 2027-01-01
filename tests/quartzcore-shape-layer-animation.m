// Copyright (C) 2026 Lubos Dolezel
//
// CARenderer draws a CAShapeLayer with the values its animations give the shape properties (path,
// fillColor, strokeColor, strokeEnd, lineWidth), also when the layer's own path is nil, as
// animation libraries leave it; presentationLayer has the same values, and without the animation the
// layer's own values show again. Documented: these properties are animatable. Also: key-value coding
// sets and reads the colour and path properties.
// Needs a GL-capable backend (X11 on Xvfb).
// Exit 2/3: no GL context; otherwise 1 if a check failed.
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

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
static BOOL isColor(int x, int y, int r, int g, int b) {
    const unsigned char *p = pixels + (y * W + x) * 4;
    return near(p[0], r) && near(p[1], g) && near(p[2], b);
}
#define RED(x, y) isColor(x, y, 255, 0, 0)
#define BLUE(x, y) isColor(x, y, 0, 0, 255)
#define CLEAR(x, y) isColor(x, y, 128, 128, 128)

// Halfway through its time, from one value to another.
static CABasicAnimation *halfway(NSString *key, id from, id to) {
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath: key];
    a.fromValue = from;
    a.toValue = to;
    a.duration = 1000;
    a.beginTime = CACurrentMediaTime() - 500;
    return a;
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

        CGColorRef red = CGColorCreateGenericRGB(1, 0, 0, 1);
        CGColorRef blue = CGColorCreateGenericRGB(0, 0, 1, 1);
        CGPathRef small = CGPathCreateWithRect(CGRectMake(4, 4, 8, 8), NULL);
        CGPathRef large = CGPathCreateWithRect(CGRectMake(4, 4, 24, 24), NULL);
        layer.fillColor = red;

        render();
        CHECK(CLEAR(8, 8), "no path: nothing");

        // A path animation on a layer without a path, in a group that repeats for ever.
        CAKeyframeAnimation *paths = [CAKeyframeAnimation animationWithKeyPath: @"path"];
        paths.values = @[(id) small, (id) large];
        paths.duration = 1000;
        CAAnimationGroup *group = [CAAnimationGroup animation];
        group.animations = @[paths];
        group.duration = 1000;
        group.repeatCount = HUGE_VALF;
        group.beginTime = CACurrentMediaTime() - 500;
        [layer addAnimation: group forKey: @"path"];
        render();
        CHECK(RED(8, 8) && RED(18, 18), "path halfway: a square of 16 is filled");
        CHECK(CLEAR(24, 24) && CLEAR(2, 2), "path halfway: and no more");
        CGRect box = CGPathGetBoundingBox([(CAShapeLayer *) layer.presentationLayer path]);
        CHECK(fabs(box.size.width - 16) < 0.5, "presentation path width %g", box.size.width);
        CHECK(layer.path == NULL, "the layer's own path stays nil");

        [layer removeAllAnimations];
        render();
        CHECK(CLEAR(8, 8), "without the animation the layer's own nil path shows");

        layer.path = large;
        [layer addAnimation: halfway(@"fillColor", (id) blue, (id) blue) forKey: @"fillColor"];
        render();
        CHECK(BLUE(8, 8), "fillColor from the animation");
        [layer removeAllAnimations];
        render();
        CHECK(RED(8, 8), "the layer's own fillColor again");

        // strokeEnd and lineWidth of a horizontal line from x = 4 to 36.
        CGMutablePathRef line = CGPathCreateMutable();
        CGPathMoveToPoint(line, NULL, 4, 20);
        CGPathAddLineToPoint(line, NULL, 36, 20);
        layer.path = line;
        layer.fillColor = NULL;
        layer.strokeColor = blue;
        layer.lineWidth = 2;
        [layer addAnimation: halfway(@"strokeEnd", @0, @1) forKey: @"strokeEnd"];
        render();
        CHECK(BLUE(12, 20) && CLEAR(28, 20), "strokeEnd halfway: the first half");
        [layer removeAllAnimations];
        [layer addAnimation: halfway(@"lineWidth", @2, @14) forKey: @"lineWidth"];
        render();
        CHECK(BLUE(20, 23) && CLEAR(20, 26), "lineWidth halfway is 8");
        [layer removeAllAnimations];
        render();
        CHECK(BLUE(28, 20) && CLEAR(20, 23), "the layer's own stroke again");

        // Key-value coding sets the path and colours, and reads them back.
        CAShapeLayer *coded = [CAShapeLayer layer];
        [coded setValue: (id) small forKey: @"path"];
        CHECK(coded.path != NULL && CGPathEqualToPath(coded.path, small), "setValue:forKey: path");
        CHECK([coded valueForKey: @"path"] != nil, "valueForKey: path");
        [coded setValue: (id) large forKeyPath: @"path"];
        CHECK(coded.path != NULL && CGPathEqualToPath(coded.path, large), "setValue:forKeyPath: path");
        [coded setValue: (id) blue forKeyPath: @"fillColor"];
        CHECK(coded.fillColor != NULL && CGColorEqualToColor(coded.fillColor, blue), "setValue: fillColor");
        [coded setValue: (id) blue forKey: @"strokeColor"];
        CHECK(coded.strokeColor != NULL && CGColorEqualToColor(coded.strokeColor, blue), "setValue: strokeColor");
        CHECK([coded valueForKey: @"fillColor"] != nil, "valueForKey: fillColor");
        [coded setValue: (id) blue forKey: @"backgroundColor"];
        CHECK(coded.backgroundColor != NULL && CGColorEqualToColor(coded.backgroundColor, blue), "setValue: backgroundColor");
        [coded setValue: (id) small forKey: @"shadowPath"];
        CHECK(coded.shadowPath != NULL && CGPathEqualToPath(coded.shadowPath, small), "setValue: shadowPath");
        coded.path = large;
        CHECK([coded valueForKey: @"path"] != nil && CGPathEqualToPath((CGPathRef) [coded valueForKey: @"path"], large),
              "valueForKey: after -setPath:");
        [coded setValue: nil forKey: @"path"];
        CHECK(coded.path == NULL, "setValue:nil path");
        [coded setValue: @4 forKeyPath: @"lineWidth"];
        CHECK(coded.lineWidth == 4, "setValue: lineWidth");

        CHECK(glGetError() == GL_NO_ERROR, "GL error");
        [view unlockFocus];
        [NSOpenGLContext clearCurrentContext];
        [window release];
        CGColorRelease(red);
        CGColorRelease(blue);
        CGPathRelease(small);
        CGPathRelease(large);
        CGPathRelease(line);
        if (failures == 0)
            puts("PASS: a shape layer is drawn with the animated values of its shape properties");
        return failures != 0;
    }
}
