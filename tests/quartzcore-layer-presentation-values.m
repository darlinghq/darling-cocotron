/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -fno-objc-arc -framework AppKit -framework QuartzCore -framework OpenGL -DGL_GLEXT_PROTOTYPES
//
// The presentation copy of a shape, text or gradient layer has the values of its own properties, with
// the animated ones as they are now, and the layer is drawn with them. -initWithLayer: gives a subclass
// these values only for the presentation copy. Passes on macOS 26. Draws into an offscreen framebuffer,
// so it needs a GL display (Wayland or X11).
#import <AppKit/AppKit.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdio.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { failures++; printf("FAIL line %d: %s\n", __LINE__, #cond); } } while (0)

static BOOL near(double a, double b) {
    return fabs(a - b) < 0.001;
}

static BOOL shapeHadValues, textHadValues;

@interface Shape : CAShapeLayer
@end
@implementation Shape
- (instancetype) initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    shapeHadValues = self.path != NULL && self.lineWidth == 3;
    return self;
}
@end

@interface Text : CATextLayer
@end
@implementation Text
- (instancetype) initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    textHadValues = [self.string isEqual: @"text"] && self.fontSize == 12;
    return self;
}
@end

static CARenderer *renderer;
static CGColorRef red, black, blue;

static void render(void) {
    [CATransaction flush];
    [CATransaction setDisableActions: YES]; // of the transaction that starts here
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    if ([renderer respondsToSelector: @selector(addUpdateRect:)])
        [renderer addUpdateRect: renderer.bounds];
    [renderer render];
    [renderer endFrame];
    glFinish();
}

static int channel(int x, int y, int index) {
    GLubyte pixel[4] = {0};
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    return pixel[index];
}

static BOOL redAt(int x, int y) {
    return channel(x, y, 0) > 200;
}

// The last column with something red in the rows of the text.
static int textEnd(void) {
    static GLubyte rows[30 * 200 * 4];
    int last = 0;
    glReadPixels(0, 60, 200, 30, GL_RGBA, GL_UNSIGNED_BYTE, rows);
    for (int i = 0; i < 30 * 200; i++)
        if (rows[i * 4] > 100 && i % 200 > last)
            last = i % 200;
    return last;
}

// An animation that stands still at a quarter of the way.
static void hold(CALayer *layer, NSString *key, id from, id to) {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: key];
    animation.fromValue = from;
    animation.toValue = to;
    animation.duration = 100;
    animation.speed = 0;
    animation.timeOffset = 25;
    [layer addAnimation: animation forKey: key];
}

static CGPathRef rectangle(CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    return (CGPathRef) [(id) CGPathCreateWithRect(CGRectMake(x, y, width, height), NULL) autorelease];
}

static CAShapeLayer *line(CALayer *root, CGFloat y) {
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 10, y);
    CGPathAddLineToPoint(path, NULL, 110, y);
    CAShapeLayer *layer = [CAShapeLayer layer];
    layer.path = path;
    CGPathRelease(path);
    layer.fillColor = NULL;
    layer.strokeColor = red;
    layer.lineWidth = 10;
    [root addSublayer: layer];
    return layer;
}

static void checkValues(CALayer *root) {
    Shape *shape = [Shape layer];
    CGPathRef path = rectangle(1, 2, 30, 40);
    shape.path = path;
    shape.fillColor = red;
    shape.fillRule = kCAFillRuleEvenOdd;
    shape.strokeColor = blue;
    shape.strokeStart = 0.1;
    shape.strokeEnd = 0.9;
    shape.lineWidth = 3;
    shape.miterLimit = 4;
    shape.lineCap = kCALineCapRound;
    shape.lineJoin = kCALineJoinBevel;
    shape.lineDashPhase = 2;
    shape.lineDashPattern = @[@3, @4];
    Text *text = [Text layer];
    text.frame = CGRectMake(0, 0, 50, 20);
    text.string = @"text";
    text.font = (CFTypeRef) @"Courier";
    text.fontSize = 12;
    text.foregroundColor = red;
    text.wrapped = YES;
    text.alignmentMode = kCAAlignmentRight;
    text.truncationMode = kCATruncationEnd;
    text.allowsFontSubpixelQuantization = YES;
    [root addSublayer: shape];
    [root addSublayer: text];
    hold(shape, @"opacity", @0, @1); // a layer without a window or an animation may have no copy
    hold(text, @"opacity", @0, @1);
    render();

    shapeHadValues = textHadValues = NO;
    Shape *shape2 = shape.presentationLayer;
    CHECK(shape2 != nil && shape2 != shape && shapeHadValues);
    CHECK(shape2.path != NULL && CGPathEqualToPath(shape2.path, path));
    CHECK(CGColorEqualToColor(shape2.fillColor, red) && CGColorEqualToColor(shape2.strokeColor, blue));
    CHECK([shape2.fillRule isEqualToString: kCAFillRuleEvenOdd]);
    CHECK(near(shape2.strokeStart, 0.1) && near(shape2.strokeEnd, 0.9));
    CHECK(shape2.lineWidth == 3 && shape2.miterLimit == 4 && shape2.lineDashPhase == 2);
    CHECK([shape2.lineCap isEqualToString: kCALineCapRound] && [shape2.lineJoin isEqualToString: kCALineJoinBevel]);
    CHECK([shape2.lineDashPattern isEqualToArray: shape.lineDashPattern]);

    Text *text2 = text.presentationLayer;
    CHECK(text2 != nil && text2 != text && textHadValues);
    CHECK([text2.string isEqual: @"text"] && [(id) text2.font isEqual: @"Courier"] && text2.fontSize == 12);
    CHECK(CGColorEqualToColor(text2.foregroundColor, red) && text2.wrapped);
    CHECK([text2.alignmentMode isEqualToString: kCAAlignmentRight]);
    CHECK([text2.truncationMode isEqualToString: kCATruncationEnd] && text2.allowsFontSubpixelQuantization);

    // Any other copy starts with the defaults
    Shape *shape3 = [[[Shape alloc] initWithLayer: shape] autorelease];
    Text *text3 = [[[Text alloc] initWithLayer: text] autorelease];
    CHECK(!shapeHadValues && shape3.path == NULL && shape3.lineWidth == 1);
    CHECK(!textHadValues && text3.string == nil && text3.fontSize == 36);

    hold(shape, @"path", (id) path, (id) rectangle(5, 2, 34, 40));
    hold(shape, @"strokeEnd", @0, @1);
    hold(shape, @"lineWidth", @0, @8);
    hold(shape, @"lineDashPhase", @0, @4);
    hold(shape, @"fillColor", (id) black, (id) red);
    hold(text, @"fontSize", @10, @50);
    render();
    shape2 = shape.presentationLayer;
    text2 = text.presentationLayer;
    CHECK(near(shape2.strokeEnd, 0.25) && near(shape2.lineWidth, 2) && near(shape2.lineDashPhase, 1));
    CGRect box = CGPathGetBoundingBox(shape2.path);
    CHECK(near(box.origin.x, 2) && near(box.size.width, 31));
    CGFloat level = CGColorGetComponents(shape2.fillColor)[0];
    CHECK(level > 0.05 && level < 0.95);
    CHECK(near(text2.fontSize, 20));
    CHECK(near(shape.strokeEnd, 0.9) && text.fontSize == 12);
    [shape removeFromSuperlayer];
    [text removeFromSuperlayer];
}

static void checkDrawing(CALayer *root) {
    CAShapeLayer *stroke = line(root, 10), *wide = line(root, 100);
    hold(stroke, @"strokeEnd", @0, @1);
    hold(wide, @"lineWidth", @0, @80);
    CAShapeLayer *moving = [CAShapeLayer layer];
    moving.path = rectangle(80, 40, 20, 20);
    moving.fillColor = red;
    [root addSublayer: moving];
    hold(moving, @"path", (id) rectangle(0, 40, 20, 20), (id) rectangle(80, 40, 20, 20));
    CAGradientLayer *edge = [CAGradientLayer layer];
    edge.frame = CGRectMake(100, 140, 100, 50);
    edge.startPoint = CGPointMake(0, 0.5);
    edge.endPoint = CGPointMake(1, 0.5);
    edge.colors = @[(id) red, (id) black];
    edge.locations = @[@0.8, @0.8];
    [root addSublayer: edge];
    hold(edge, @"locations", @[@0, @0], @[@0.8, @0.8]);
    CAGradientLayer *mixed = [CAGradientLayer layer];
    mixed.frame = CGRectMake(0, 140, 50, 50);
    mixed.colors = @[(id) red, (id) red];
    [root addSublayer: mixed];
    hold(mixed, @"colors", @[(id) red, (id) red], @[(id) blue, (id) blue]);
    CATextLayer *text = [CATextLayer layer];
    text.frame = CGRectMake(0, 60, 200, 30);
    text.string = @"HHHHHHHH";
    text.fontSize = 24;
    text.foregroundColor = red;
    [root addSublayer: text];
    hold(text, @"fontSize", @4, @20); // 8, a third of the size

    for (int i = 0; i < 2; i++) { // the second frame has everything in place
        render();
        CHECK(redAt(30, 10) && !redAt(45, 10));
        CHECK(redAt(60, 108) && !redAt(60, 113));
        CHECK(redAt(30, 50) && !redAt(10, 50) && !redAt(90, 50));
        CHECK(redAt(110, 165) && !redAt(130, 165));
        CHECK(textEnd() > 25 && textEnd() < 70);
        CHECK(channel(25, 165, 0) > 60 && channel(25, 165, 0) < 250 && channel(25, 165, 2) > 20);
    }

    // -renderInContext: draws the values of the properties
    static GLubyte bits[200 * 200 * 4];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(bits, 200, 200, 8, 800, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    [root renderInContext: context];
    CGContextRelease(context);
#define RED(x, y) (bits[((199 - (y)) * 200 + (x)) * 4] > 100)
    CHECK(RED(30, 10) && RED(100, 10));
    CHECK(RED(60, 103) && !RED(60, 108));
    CHECK(RED(90, 50) && !RED(30, 50));
    CHECK(RED(150, 165));

    // Without the animations the layers show their own values again
    for (CALayer *layer in root.sublayers)
        [layer removeAllAnimations];
    render();
    CHECK(redAt(30, 10) && redAt(100, 10));
    CHECK(redAt(60, 103) && !redAt(60, 108));
    CHECK(redAt(90, 50) && !redAt(30, 50));
    printf("text ends at %d\n", textEnd()); // macOS keeps the size of the animation here
    CHECK(channel(25, 165, 0) > 250 && channel(25, 165, 2) < 5);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication]; // registers the window system's display with CGL
        CGLPixelFormatAttribute attributes[] = {kCGLPFAColorSize, 24, 0};
        CGLPixelFormatObj format = NULL;
        CGLContextObj context = NULL;
        GLint screens = 0;
        CGLChoosePixelFormat(attributes, &format, &screens);
        if (format == NULL || CGLCreateContext(format, NULL, &context) != kCGLNoError) {
            printf("FAIL: no GL context\n");
            return 1;
        }
        CGLSetCurrentContext(context);
        GLuint framebuffer = 0, colors = 0;
        glGenFramebuffersEXT(1, &framebuffer);
        glBindFramebufferEXT(GL_FRAMEBUFFER_EXT, framebuffer);
        glGenRenderbuffersEXT(1, &colors);
        glBindRenderbufferEXT(GL_RENDERBUFFER_EXT, colors);
        glRenderbufferStorageEXT(GL_RENDERBUFFER_EXT, GL_RGBA8, 200, 200);
        glFramebufferRenderbufferEXT(GL_FRAMEBUFFER_EXT, GL_COLOR_ATTACHMENT0_EXT, GL_RENDERBUFFER_EXT, colors);
        CHECK(glCheckFramebufferStatusEXT(GL_FRAMEBUFFER_EXT) == GL_FRAMEBUFFER_COMPLETE_EXT);
        glViewport(0, 0, 200, 200);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, 200, 0, 200, -1, 1);

        red = CGColorCreateGenericRGB(1, 0, 0, 1);
        black = CGColorCreateGenericRGB(0, 0, 0, 1);
        blue = CGColorCreateGenericRGB(0, 0, 1, 1);
        [CATransaction setDisableActions: YES];
        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(0, 0, 200, 200);
        renderer = [CARenderer rendererWithCGLContext: context options: nil];
        renderer.layer = root;
        renderer.bounds = CGRectMake(0, 0, 200, 200);
        checkValues(root);
        checkDrawing(root);
    }
    puts(failures == 0 ? "PASSED" : "FAILED");
    return failures != 0;
}
