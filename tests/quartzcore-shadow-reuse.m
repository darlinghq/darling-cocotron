// Copyright (C) 2026 Lubos Dolezel
//
// Shadow-cache invalidation through public QuartzCore API, rendered into an
// offscreen framebuffer. Every changed scene is compared byte for byte with a
// renderer that has never drawn it.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SIZE = 640 };
static CGLContextObj context;
static GLuint framebuffer;
static uint8_t beforePixels[SIZE * SIZE * 4];
static uint8_t actualPixels[SIZE * SIZE * 4];
static uint8_t freshPixels[SIZE * SIZE * 4];
static int failures;

@interface ShadowDrawingDelegate : NSObject <CALayerDelegate> {
@public
    CGFloat alpha;
}
@end

@implementation ShadowDrawingDelegate
- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) graphics {
    CGContextSetRGBFillColor(graphics, 1, 1, 1, alpha);
    CGContextFillRect(graphics, [layer bounds]);
}
@end

static void expect(BOOL ok, const char *name) {
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    failures += !ok;
}

static void makeFramebufferForContext(CGLContextObj *contextOut, GLuint *framebufferOut) {
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    GLint count = 0;
    GLuint renderbuffer;

    CGLChoosePixelFormat(attributes, &format, &count);
    CGLCreateContext(format, NULL, contextOut);
    CGLReleasePixelFormat(format);
    CGLSetCurrentContext(*contextOut);
    glGenFramebuffers(1, framebufferOut);
    glBindFramebuffer(GL_FRAMEBUFFER, *framebufferOut);
    glGenRenderbuffers(1, &renderbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIZE, SIZE);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        puts("FAIL no framebuffer");
        exit(1);
    }
}

static void makeFramebuffer(void) {
    makeFramebufferForContext(&context, &framebuffer);
}

static CGColorRef color(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    return CGColorCreateGenericRGB(red, green, blue, alpha);
}

static void setBackground(CALayer *layer, CGFloat alpha) {
    CGColorRef value = color(1, 1, 1, alpha);
    [layer setBackgroundColor: value];
    CGColorRelease(value);
}

static CGImageRef imageWithAlpha(CGFloat alpha) {
    uint8_t data[16 * 16 * 4];
    for (NSUInteger i = 0; i < sizeof(data); i += 4) {
        CGFloat coverage = ((i / 4) % 16) < 8 ? alpha : 0;
        data[i] = 255 * coverage;
        data[i + 1] = 255 * coverage;
        data[i + 2] = 255 * coverage;
        data[i + 3] = 255 * coverage;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(data, 16, 16, 8, 64, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    CGColorSpaceRelease(space);
    return image;
}

static CALayer *newRoot(void) {
    CALayer *root = [CALayer layer];
    [root setFrame: CGRectMake(0, 0, SIZE, SIZE)];
    // CARenderer clears to black, on which the black shadows would not show.
    CGColorRef gray = color(0.5, 0.5, 0.5, 1);
    [root setBackgroundColor: gray];
    CGColorRelease(gray);
    return root;
}

static CARenderer *newRenderer(void) {
    return [[CARenderer rendererWithCGLContext: context options: nil] retain];
}

static CARenderer *newRendererForContext(CGLContextObj rendererContext) {
    return [[CARenderer rendererWithCGLContext: rendererContext options: nil] retain];
}

static CALayer *newCaster(CALayer *root) {
    CALayer *layer = [CALayer layer];
    [layer setFrame: CGRectMake(80, 80, 120, 120)];
    setBackground(layer, 0.75);
    [layer setShadowOpacity: 0.9];
    [layer setShadowRadius: 10];
    [layer setShadowOffset: CGSizeMake(150, 0)];
    [root addSublayer: layer];
    return layer;
}

static void draw(CARenderer *renderer, CALayer *root, uint8_t *pixels) {
    [renderer setLayer: root];
    [renderer setBounds: CGRectMake(0, 0, SIZE, SIZE)];
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [renderer render];
    [renderer endFrame];
    glFinish();
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static void compareFresh(const char *name, CARenderer *renderer, CALayer *root) {
    draw(renderer, root, actualPixels);
    CARenderer *fresh = newRenderer();
    draw(fresh, root, freshPixels);
    expect(memcmp(actualPixels, freshPixels, sizeof(actualPixels)) == 0, name);
    [fresh release];
}

typedef struct {
    CALayer *root;
    CALayer *caster;
    CALayer *child;
    ShadowDrawingDelegate *delegate;
} Scene;

typedef void (*SceneChange)(Scene *scene);

static Scene makeScene(void) {
    Scene scene;
    scene.root = newRoot();
    scene.caster = newCaster(scene.root);
    scene.child = [CALayer layer];
    [scene.child setFrame: CGRectMake(20, 20, 50, 60)];
    setBackground(scene.child, 0.5);
    [scene.caster addSublayer: scene.child];
    scene.delegate = nil;
    return scene;
}

static void runPreparedChange(const char *name, SceneChange prepare, SceneChange change) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    Scene scene = makeScene();
    if (prepare != NULL)
        prepare(&scene);
    CARenderer *renderer = newRenderer();
    draw(renderer, scene.root, beforePixels);
    draw(renderer, scene.root, beforePixels);
    change(&scene);
    compareFresh(name, renderer, scene.root);
    [renderer release];
    [pool drain];
}

static void runChange(const char *name, SceneChange change) {
    runPreparedChange(name, NULL, change);
}

static void changeBoundsOrigin(Scene *s) {
    [s->caster setBounds: CGRectMake(12, 9, 120, 120)];
}
static void changeBoundsSize(Scene *s) {
    [s->caster setBounds: CGRectMake(0, 0, 150, 90)];
}
static void changeAnchor(Scene *s) {
    [s->caster setAnchorPoint: CGPointMake(0.2, 0.8)];
}
static void changeTransformScale(Scene *s) {
    [s->caster setTransform: CATransform3DMakeScale(1.35, 0.75, 1)];
}
static void changeParentFlipped(Scene *s) {
    [s->root setGeometryFlipped: YES];
}
static void changeSublayerTransform(Scene *s) {
    [s->caster setSublayerTransform: CATransform3DMakeRotation(0.3, 0, 0, 1)];
}
static void changeChildPosition(Scene *s) {
    [s->child setPosition: CGPointMake(75, 30)];
}
static void changeChildTransform(Scene *s) {
    [s->child setTransform: CATransform3DMakeRotation(0.5, 0, 0, 1)];
}
static void changeChildHidden(Scene *s) {
    [s->child setHidden: YES];
}
static void changeChildOpacity(Scene *s) {
    [s->child setOpacity: 0.2];
}
static void changeChildGeometryFlipped(Scene *s) {
    [s->child setGeometryFlipped: YES];
}
static void changeBackground(Scene *s) {
    setBackground(s->caster, 0.2);
}
static void prepareBorder(Scene *s) {
    [s->caster setBackgroundColor: NULL];
    [s->caster setBorderWidth: 4];
    CGColorRef value = color(1, 1, 1, 0.8);
    [s->caster setBorderColor: value];
    CGColorRelease(value);
}
static void changeBorderWidth(Scene *s) {
    [s->caster setBorderWidth: 13];
}
static void changeBorderColor(Scene *s) {
    CGColorRef value = color(1, 1, 1, 0.25);
    [s->caster setBorderColor: value];
    CGColorRelease(value);
}
static void prepareRounded(Scene *s) {
    [s->caster setCornerRadius: 25];
}
static void changeCornerRadius(Scene *s) {
    [s->caster setCornerRadius: 45];
}
static void changeMaskedCorners(Scene *s) {
    [s->caster setMaskedCorners: kCALayerMinXMinYCorner | kCALayerMaxXMaxYCorner];
}
static void changeCornerCurve(Scene *s) {
    [s->caster setCornerCurve: kCACornerCurveContinuous];
}
static void prepareOutsideChild(Scene *s) {
    [s->child setFrame: CGRectMake(80, 80, 80, 80)];
}
static void changeMasksToBounds(Scene *s) {
    [s->caster setMasksToBounds: YES];
}
static void changeMask(Scene *s) {
    CALayer *mask = [CALayer layer];
    [mask setFrame: CGRectMake(0, 0, 60, 120)];
    setBackground(mask, 1);
    [s->caster setMask: mask];
}
static void prepareContents(Scene *s) {
    [s->caster setBackgroundColor: NULL];
    CGImageRef image = imageWithAlpha(0.8);
    [s->caster setContents: (id) image];
    CGImageRelease(image);
}
static void changeContents(Scene *s) {
    CGImageRef image = imageWithAlpha(0.35);
    [s->caster setContents: (id) image];
    CGImageRelease(image);
}
static void changeContentsGravity(Scene *s) {
    [s->caster setContentsGravity: kCAGravityCenter];
}
static void changeContentsRect(Scene *s) {
    [s->caster setContentsRect: CGRectMake(0, 0, 0.5, 1)];
}
static void changeContentsCenter(Scene *s) {
    [s->caster setContentsCenter: CGRectMake(0.25, 0.25, 0.5, 0.5)];
}
static void changeContentsScale(Scene *s) {
    [s->caster setContentsScale: 2];
}
static void prepareCenteredContents(Scene *s) {
    prepareContents(s);
    [s->caster setContentsGravity: kCAGravityCenter];
}
static void changeNeedsDisplay(Scene *s) {
    [s->caster setBackgroundColor: NULL];
    s->delegate = [[[ShadowDrawingDelegate alloc] init] autorelease];
    s->delegate->alpha = 0.25;
    [s->caster setDelegate: s->delegate];
    [s->caster setNeedsDisplay];
}
static void changeOrder(Scene *s) {
    CALayer *second = [CALayer layer];
    [second setFrame: CGRectMake(35, 15, 70, 70)];
    setBackground(second, 0.8);
    [s->caster insertSublayer: second below: s->child];
    [s->caster insertSublayer: s->child below: second];
}
static void changeInsertion(Scene *s) {
    CALayer *second = [CALayer layer];
    [second setFrame: CGRectMake(60, 5, 50, 100)];
    setBackground(second, 0.6);
    [s->caster addSublayer: second];
}
static void changeRemoval(Scene *s) {
    [s->child removeFromSuperlayer];
}
static void prepareChildShadow(Scene *s) {
    [s->child setShadowOpacity: 0.8];
    [s->child setShadowRadius: 4];
    [s->child setShadowOffset: CGSizeMake(35, 0)];
}
static void changeChildShadowRadius(Scene *s) {
    [s->child setShadowRadius: 9];
}
static void changeChildShadowOffset(Scene *s) {
    [s->child setShadowOffset: CGSizeMake(15, 20)];
}
static void changeChildShadowOpacity(Scene *s) {
    [s->child setShadowOpacity: 0.25];
}
static void changeChildShadowColor(Scene *s) {
    CGColorRef value = color(1, 0, 0, 1);
    [s->child setShadowColor: value];
    CGColorRelease(value);
}
static void changeFilters(Scene *s) {
    [s->caster setFilters: [NSArray arrayWithObject: @"unhandled-filter"]];
}
static void changeBackgroundFilters(Scene *s) {
    [s->caster setBackgroundFilters: [NSArray arrayWithObject: @"unhandled-filter"]];
}
static void changeCompositingFilter(Scene *s) {
    [s->caster setCompositingFilter: @"unhandled-filter"];
}

static void testBaseInputs(void) {
    runChange("bounds origin", changeBoundsOrigin);
    runChange("bounds size and raster size", changeBoundsSize);
    runChange("anchor point", changeAnchor);
    runChange("transform scale and raster scale/level", changeTransformScale);
    runChange("parent flipped", changeParentFlipped);
    runChange("sublayer transform", changeSublayerTransform);
    runChange("descendant position", changeChildPosition);
    runChange("descendant transform", changeChildTransform);
    runChange("descendant hidden", changeChildHidden);
    runChange("descendant opacity", changeChildOpacity);
    runChange("descendant geometry flipped", changeChildGeometryFlipped);
    runChange("background colour alpha", changeBackground);
    runPreparedChange("border width", prepareBorder, changeBorderWidth);
    runPreparedChange("border colour", prepareBorder, changeBorderColor);
    runChange("corner radius", changeCornerRadius);
    runPreparedChange("masked corners", prepareRounded, changeMaskedCorners);
    runPreparedChange("corner curve", prepareRounded, changeCornerCurve);
    runPreparedChange("masksToBounds", prepareOutsideChild, changeMasksToBounds);
    runChange("mask", changeMask);
    runPreparedChange("contents", prepareContents, changeContents);
    runPreparedChange("contents gravity", prepareContents, changeContentsGravity);
    runPreparedChange("contents rect", prepareContents, changeContentsRect);
    runPreparedChange("contents center", prepareContents, changeContentsCenter);
    runPreparedChange("contents scale", prepareCenteredContents, changeContentsScale);
    runChange("redraw after setNeedsDisplay", changeNeedsDisplay);
    runChange("sublayer order", changeOrder);
    runChange("sublayer insertion", changeInsertion);
    runChange("sublayer removal", changeRemoval);
    runPreparedChange("sublayer shadow radius", prepareChildShadow, changeChildShadowRadius);
    runPreparedChange("sublayer shadow offset", prepareChildShadow, changeChildShadowOffset);
    runPreparedChange("sublayer shadow opacity", prepareChildShadow, changeChildShadowOpacity);
    runPreparedChange("sublayer shadow colour", prepareChildShadow, changeChildShadowColor);
    runChange("filters reject reuse", changeFilters);
    runChange("background filters reject reuse", changeBackgroundFilters);
    runChange("compositing filter rejects reuse", changeCompositingFilter);
}

static void testRedraw(void) {
    CALayer *root = newRoot();
    CALayer *caster = newCaster(root);
    [caster setBackgroundColor: NULL];
    ShadowDrawingDelegate *delegate = [[ShadowDrawingDelegate alloc] init];
    delegate->alpha = 0.8;
    [caster setDelegate: delegate];
    [caster setNeedsDisplay];
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    delegate->alpha = 0.25;
    [caster setNeedsDisplay];
    compareFresh("redraw through the same layer backing", renderer, root);
    [renderer release];
    [delegate release];
}

static void testPathAndDrawingClasses(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = newRoot();
    CAShapeLayer *shape = [CAShapeLayer layer];
    [shape setFrame: CGRectMake(80, 80, 120, 120)];
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddEllipseInRect(path, NULL, CGRectMake(10, 10, 80, 90));
    [shape setPath: path];
    CGColorRef shapeColor = color(1, 1, 1, 0.7);
    [shape setFillColor: shapeColor];
    CGColorRelease(shapeColor);
    [shape setShadowOpacity: 1];
    [shape setShadowRadius: 8];
    [shape setShadowOffset: CGSizeMake(150, 0)];
    [root addSublayer: shape];
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    CGPathAddRect(path, NULL, CGRectMake(75, 0, 40, 35));
    [shape setPath: path];
    compareFresh("shape path value and mutable source path", renderer, root);
    shapeColor = color(1, 1, 1, 1);
    [shape setStrokeColor: shapeColor];
    CGColorRelease(shapeColor);
    [shape setLineWidth: 14];
    [shape setStrokeStart: 0.2];
    [shape setStrokeEnd: 0.75];
    compareFresh("shape fill, stroke and line properties", renderer, root);
    CGPathRelease(path);
    [renderer release];

    root = newRoot();
    CATextLayer *text = [CATextLayer layer];
    [text setFrame: CGRectMake(60, 80, 180, 90)];
    [text setString: @"shadow"];
    [text setFontSize: 36];
    [text setShadowOpacity: 1];
    [text setShadowRadius: 8];
    [text setShadowOffset: CGSizeMake(180, 0)];
    [root addSublayer: text];
    renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    [text setString: @"changed"];
    [text setFontSize: 28];
    [text setWrapped: YES];
    [text setAlignmentMode: kCAAlignmentRight];
    compareFresh("text properties", renderer, root);
    [renderer release];

    root = newRoot();
    CAGradientLayer *gradient = [CAGradientLayer layer];
    [gradient setFrame: CGRectMake(80, 80, 130, 120)];
    CGColorRef opaque = color(1, 1, 1, 1);
    CGColorRef clear = color(1, 1, 1, 0);
    [gradient setColors: [NSArray arrayWithObjects: (id) opaque, (id) clear, nil]];
    [gradient setShadowOpacity: 1];
    [gradient setShadowRadius: 8];
    [gradient setShadowOffset: CGSizeMake(160, 0)];
    [root addSublayer: gradient];
    renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    [gradient setLocations: [NSArray arrayWithObjects: [NSNumber numberWithDouble: 0.2],
                                                       [NSNumber numberWithDouble: 0.6], nil]];
    [gradient setStartPoint: CGPointMake(0, 0.5)];
    [gradient setEndPoint: CGPointMake(1, 0.5)];
    compareFresh("gradient properties", renderer, root);
    [renderer release];
    CGColorRelease(opaque);
    CGColorRelease(clear);
    [pool drain];
}

static void testPathRasterAndAllowedChanges(void) {
    CALayer *root = newRoot();
    CALayer *layer = newCaster(root);
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, CGRectMake(10, 10, 90, 90));
    [layer setShadowPath: path];
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    CGPathAddEllipseInRect(path, NULL, CGRectMake(20, 20, 30, 30));
    compareFresh("mutable shadowPath is copied", renderer, root);

    [layer setPosition: CGPointMake(250, 170)];
    CGColorRef red = color(1, 0, 0, 1);
    [layer setShadowColor: red];
    CGColorRelease(red);
    [layer setShadowOpacity: 0.35];
    [layer setShadowOffset: CGSizeMake(80, 25)];
    compareFresh("moved, recoloured, faded and offset", renderer, root);

    [layer setShadowRadius: 18];
    compareFresh("shadow radius and sigma", renderer, root);
    CGPathRelease(path);
    path = CGPathCreateMutable();
    CGPathAddEllipseInRect(path, NULL, CGRectMake(0, 0, 110, 70));
    [layer setShadowPath: path];
    CGPathRelease(path);
    compareFresh("shadowPath replacement", renderer, root);

    [layer setShadowOpacity: 0];
    draw(renderer, root, beforePixels);
    [layer setShadowOpacity: 0.8];
    compareFresh("shadow removed and set again", renderer, root);
    [renderer release];
}

static void testDeepAndEqual(void) {
    CALayer *root = newRoot();
    CALayer *a = newCaster(root);
    CALayer *b = [CALayer layer];
    CALayer *c = [CALayer layer];
    CALayer *d = [CALayer layer];
    [b setFrame: CGRectMake(5, 5, 90, 90)];
    [c setFrame: CGRectMake(5, 5, 70, 70)];
    [d setFrame: CGRectMake(5, 5, 40, 40)];
    setBackground(d, 0.7);
    [a addSublayer: b];
    [b addSublayer: c];
    [c addSublayer: d];
    CALayer *equal = newCaster(root);
    [equal setPosition: CGPointMake(400, 180)];
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    [d setOpacity: 0.25];
    compareFresh("two equal shadows and change three levels down", renderer, root);
    [renderer release];
}

static void testAnimations(void) {
    CALayer *root = newRoot();
    CALayer *caster = newCaster(root);
    CALayer *child = [CALayer layer];
    [child setFrame: CGRectMake(10, 10, 80, 80)];
    setBackground(child, 1);
    [caster addSublayer: child];
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);

    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
    [animation setFromValue: [NSNumber numberWithDouble: 0.2]];
    [animation setToValue: [NSNumber numberWithDouble: 1.0]];
    [animation setDuration: 1];
    [child setSpeed: 0];
    [child setTimeOffset: 0];
    [child addAnimation: animation forKey: @"shadow-test"];
    compareFresh("animation begun", renderer, root);
    [child setTimeOffset: 0.5];
    compareFresh("animation running", renderer, root);
    [child removeAnimationForKey: @"shadow-test"];
    compareFresh("animation removed", renderer, root);
    [renderer release];
}

static void testLifetimesAndRenderers(void) {
    CALayer *root = newRoot();
    CARenderer *renderer = newRenderer();
    CALayer *old = [[CALayer alloc] init];
    [old setFrame: CGRectMake(40, 40, 80, 80)];
    setBackground(old, 1);
    [old setShadowOpacity: 1];
    [root addSublayer: old];
    draw(renderer, root, beforePixels);
    void *oldAddress = old;
    [old removeFromSuperlayer];
    [old release];

    CALayer *replacement = nil;
    for (int i = 0; i < 4096 && replacement == nil; i++) {
        CALayer *candidate = [[CALayer alloc] init];
        if ((void *) candidate == oldAddress)
            replacement = candidate;
        else
            [candidate release];
    }
    // The allocator need not hand the address out again. The new layer has to get its own shadow either way.
    if (replacement == nil) {
        printf("note layer address not reused\n");
        replacement = [[CALayer alloc] init];
    }
    {
        [replacement setFrame: CGRectMake(100, 100, 50, 110)];
        setBackground(replacement, 0.4);
        [replacement setShadowOpacity: 1];
        [replacement setShadowOffset: CGSizeMake(160, 0)];
        [root addSublayer: replacement];
        compareFresh("released layer address does not identify a cache entry", renderer, root);
        [replacement release];
    }

    CALayer *shared = newCaster(root);
    CARenderer *second = newRenderer();
    draw(renderer, root, beforePixels);
    draw(second, root, beforePixels);
    [shared setCornerRadius: 30];
    compareFresh("first of two renderers with one layer", renderer, root);
    compareFresh("second of two renderers with one layer", second, root);
    [second release];

    CALayer *keptLayer = [shared retain];
    [renderer release];
    [keptLayer setOpacity: 0.8];
    [keptLayer release];
    expect(YES, "renderer freed before layers");
}

typedef struct {
    CALayer *root;
    CALayer *layer;
    pthread_mutex_t mutex;
    pthread_cond_t condition;
    int requested;
    int ready;
    int go;
    int completed;
    BOOL stop;
} ThreadChangeState;

static void *changeLayersOnSecondThread(void *argument) {
    ThreadChangeState *state = argument;
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    pthread_mutex_lock(&state->mutex);
    while (!state->stop) {
        while (state->completed == state->requested && !state->stop)
            pthread_cond_wait(&state->condition, &state->mutex);
        if (state->stop)
            break;
        int frame = state->completed;
        state->ready++;
        pthread_cond_signal(&state->condition);
        while (state->go != state->requested && !state->stop)
            pthread_cond_wait(&state->condition, &state->mutex);
        if (state->stop)
            break;
        pthread_mutex_unlock(&state->mutex);

        if (frame % 11 == 0) {
            CALayer *replacement = [[CALayer alloc] init];
            [replacement setFrame: CGRectMake(60 + frame % 90, 70, 120, 120)];
            setBackground(replacement, 0.3 + (frame % 5) * 0.1);
            [replacement setShadowOpacity: 0.9];
            [replacement setShadowRadius: 10];
            [replacement setShadowOffset: CGSizeMake(150, 0)];
            [state->root addSublayer: replacement];
            [state->layer removeFromSuperlayer];
            [state->layer release];
            state->layer = replacement;
        } else if (frame % 3 == 0) {
            [state->layer setBounds: CGRectMake(frame % 9, frame % 7, 120, 120)];
        } else {
            setBackground(state->layer, 0.25 + (frame % 6) * 0.1);
        }

        pthread_mutex_lock(&state->mutex);
        state->completed++;
        pthread_cond_signal(&state->condition);
    }
    pthread_mutex_unlock(&state->mutex);
    [state->layer release];
    [pool drain];
    return NULL;
}

static void testChangesOnSecondThread(void) {
    CALayer *root = newRoot();
    CARenderer *renderer = newRenderer();
    ThreadChangeState state;
    memset(&state, 0, sizeof(state));
    state.root = root;
    state.layer = [newCaster(root) retain];
    pthread_mutex_init(&state.mutex, NULL);
    pthread_cond_init(&state.condition, NULL);
    draw(renderer, root, beforePixels);

    pthread_t thread;
    pthread_create(&thread, NULL, changeLayersOnSecondThread, &state);
    for (int frame = 0; frame < 500; frame++) {
        pthread_mutex_lock(&state.mutex);
        state.requested++;
        pthread_cond_signal(&state.condition);
        while (state.ready != state.requested)
            pthread_cond_wait(&state.condition, &state.mutex);
        state.go = state.requested;
        pthread_cond_signal(&state.condition);
        pthread_mutex_unlock(&state.mutex);
        draw(renderer, root, actualPixels);
        pthread_mutex_lock(&state.mutex);
        while (state.completed != state.requested)
            pthread_cond_wait(&state.condition, &state.mutex);
        pthread_mutex_unlock(&state.mutex);
    }
    pthread_mutex_lock(&state.mutex);
    state.stop = YES;
    pthread_cond_signal(&state.condition);
    pthread_mutex_unlock(&state.mutex);
    pthread_join(thread, NULL);
    pthread_cond_destroy(&state.condition);
    pthread_mutex_destroy(&state.mutex);

    compareFresh("second-thread changes, removal and release", renderer, root);
    [renderer release];
}

static CALayer *animatedLate;
static CFTimeInterval animationTime;

static void *addAnimationAtTime(void *argument) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: @"opacity"];
    [animation setFromValue: [NSNumber numberWithDouble: 0.3]];
    [animation setToValue: [NSNumber numberWithDouble: 0.3]];
    [animation setDuration: 100];
    while (CACurrentMediaTime() < animationTime)
        ;
    [CATransaction begin];
    [animatedLate addAnimation: animation forKey: @"opacity"];
    [CATransaction commit];
    [pool drain];
    return NULL;
}

// An animation that a second thread adds while a shadow is made may show in it, but not after it is removed.
static void testAnimationOnSecondThread(void) {
    enum { ROUNDS = 300 };
    CALayer *root = newRoot(), *layer = newCaster(root);
    CARenderer *renderer = newRenderer();
    [layer setBackgroundColor: NULL];
    for (int i = 0; i < 1000; i++) {
        CALayer *small = [CALayer layer];
        [small setFrame: CGRectMake(i % 100, i / 100, 1, 1)];
        setBackground(small, 1);
        [layer addSublayer: small];
    }
    animatedLate = [CALayer layer];
    [animatedLate setFrame: CGRectMake(40, 40, 80, 80)];
    setBackground(animatedLate, 1);
    [layer addSublayer: animatedLate];
    draw(renderer, root, beforePixels);

    CFTimeInterval frameTime = 0;
    int stale = 0;
    for (int round = -5; round < ROUNDS; round++) {
        NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
        // The next frame makes the shadow again.
        [animatedLate setHidden: YES];
        [animatedLate setHidden: NO];
        CFTimeInterval start = CACurrentMediaTime();
        pthread_t thread;
        if (round >= 0) {
            animationTime = start + frameTime * round / ROUNDS;
            pthread_create(&thread, NULL, addAnimationAtTime, NULL);
        }
        draw(renderer, root, actualPixels);
        if (round < 0) {
            frameTime = CACurrentMediaTime() - start;
        } else {
            pthread_join(thread, NULL);
            [animatedLate removeAllAnimations];
            draw(renderer, root, actualPixels);
            stale += memcmp(actualPixels, beforePixels, sizeof(actualPixels)) != 0;
        }
        [pool drain];
    }
    if (stale > 0)
        printf("     the shadow of the animation stayed in %d of %d rounds\n", stale, (int) ROUNDS);
    expect(stale == 0, "second-thread animation removed after the frame");
    [renderer release];
}

static void testContextOwnerRelease(void) {
    CGLContextObj ownedContext = NULL;
    GLuint ownedFramebuffer = 0;
    makeFramebufferForContext(&ownedContext, &ownedFramebuffer);
    CALayer *root = newRoot();
    newCaster(root);
    CARenderer *renderer = newRendererForContext(ownedContext);
    draw(renderer, root, beforePixels);
    expect(CGLGetContextRetainCount(ownedContext) >= 2,
           "renderer retains a context with a kept shadow");

    CGLSetCurrentContext(context);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    CGLReleaseContext(ownedContext);
    [renderer release];
    expect(CGLGetCurrentContext() == context,
           "context owner released before renderer");
}

static void testScissoredFrame(void) {
    CALayer *root = newRoot();
    newCaster(root);
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, 0, 8, 8);
    draw(renderer, root, actualPixels);
    glDisable(GL_SCISSOR_TEST);
    compareFresh("shadow survives a frame outside the scissor", renderer, root);
    [renderer release];
}

static void testLimit(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = newRoot();
    for (int i = 0; i < 220; i++) {
        CALayer *layer = [CALayer layer];
        [layer setFrame: CGRectMake(100, 100, 200, 200)];
        setBackground(layer, 0.01 + (i % 5) * 0.01);
        [layer setShadowOpacity: 0.03];
        [layer setShadowRadius: 10];
        [layer setShadowOffset: CGSizeMake(220, 0)];
        [root addSublayer: layer];
    }
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    draw(renderer, root, beforePixels);
    [[[root sublayers] objectAtIndex: 0] setCornerRadius: 40];
    compareFresh("more shadowed layers than the cache limit", renderer, root);
    [renderer release];
    [pool drain];
}

static void testDropTwoThousand(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    CALayer *root = newRoot();
    CARenderer *renderer = newRenderer();
    [renderer setLayer: root];
    for (int i = 0; i < 2000; i++) {
        CALayer *layer = [[CALayer alloc] init];
        [layer setFrame: CGRectMake(10, 10, 8, 8)];
        setBackground(layer, 1);
        [layer setShadowOpacity: 1];
        [layer setShadowRadius: 1];
        [root addSublayer: layer];
        draw(renderer, root, beforePixels);
        [layer removeFromSuperlayer];
        [layer release];
    }
    draw(renderer, root, beforePixels);
    expect(YES, "2000 shadowed layers made and dropped");
    [renderer release];
    [pool drain];
}

static void measure(void) {
    CALayer *root = newRoot();
    NSMutableArray *layers = [NSMutableArray array];
    for (int i = 0; i < 20; i++) {
        CALayer *layer = [CALayer layer];
        [layer setFrame: CGRectMake(20 + (i % 5) * 115, 20 + (i / 5) * 115, 200, 200)];
        setBackground(layer, 0.5);
        [layer setShadowOpacity: 0.3];
        [layer setShadowRadius: 10];
        if (i < 10) {
            CGMutablePathRef path = CGPathCreateMutable();
            CGPathAddRect(path, NULL, CGRectMake(0, 0, 200, 200));
            [layer setShadowPath: path];
            CGPathRelease(path);
        }
        [root addSublayer: layer];
        [layers addObject: layer];
    }
    CARenderer *renderer = newRenderer();
    draw(renderer, root, beforePixels);
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    for (int frame = 0; frame < 100; frame++)
        draw(renderer, root, beforePixels);
    CFAbsoluteTime unchanged = (CFAbsoluteTimeGetCurrent() - start) / 100;

    start = CFAbsoluteTimeGetCurrent();
    for (int frame = 0; frame < 100; frame++) {
        CALayer *layer = [layers objectAtIndex: frame % [layers count]];
        setBackground(layer, (frame & 1) ? 0.4 : 0.6);
        draw(renderer, root, beforePixels);
    }
    CFAbsoluteTime changing = (CFAbsoluteTimeGetCurrent() - start) / 100;
    printf("MEASURE shadow reuse unchanged %.6f seconds/frame, changing %.6f seconds/frame\n",
           unchanged, changing);
    [renderer release];
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    makeFramebuffer();
    [CATransaction setDisableActions: YES];
    testBaseInputs();
    testRedraw();
    testPathAndDrawingClasses();
    testPathRasterAndAllowedChanges();
    testDeepAndEqual();
    testAnimations();
    testLifetimesAndRenderers();
    testChangesOnSecondThread();
    testAnimationOnSecondThread();
    testContextOwnerRelease();
    testScissoredFrame();
    testLimit();
    testDropTwoThousand();
    measure();
    [pool drain];
    return failures != 0;
}
