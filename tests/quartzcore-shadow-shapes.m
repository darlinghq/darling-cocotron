// Copyright (C) 2026 Lubos Dolezel
//
// The shadow of a plain rectangle, rounded or not, looks the same however the renderer comes by it: each
// scene is compared with the same scene whose layer also has an empty sublayer, so that its silhouette is
// its own and its shadow is made in full. Sizes, radii and corners change under one renderer. Through
// public QuartzCore API into an offscreen framebuffer.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <float.h>
#include <stdio.h>
#include <stdlib.h>

enum { SIZE = 320 };
static unsigned char shared[SIZE * SIZE * 4], full[SIZE * SIZE * 4];
static CGLContextObj context;
static int failures;

typedef struct {
    CARenderer *renderer;
    CALayer *layer, *twin;
} Scene;

static Scene makeScene(BOOL whole) {
    Scene scene;
    CALayer *root = [CALayer layer];
    [root setFrame: CGRectMake(0, 0, SIZE, SIZE)];
    scene.layer = [CALayer layer];
    scene.twin = [CALayer layer];
    for (CALayer *layer in [NSArray arrayWithObjects: scene.layer, scene.twin, nil]) {
        [layer setShadowOpacity: 0.9];
        [layer setShadowOffset: CGSizeMake(5, -7)];
        CGColorRef color = CGColorCreateGenericRGB(0.8, 0.8, 0.2, 1);
        [layer setBackgroundColor: color];
        CGColorRelease(color);
        [root addSublayer: layer];
        if (whole)
            [layer addSublayer: [CALayer layer]];
    }
    scene.renderer = [CARenderer rendererWithCGLContext: context options: nil];
    [scene.renderer setLayer: root];
    [scene.renderer setBounds: CGRectMake(0, 0, SIZE, SIZE)];
    return scene;
}

static void draw(Scene scene, unsigned char *pixels) {
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    [scene.renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
    [scene.renderer render];
    [scene.renderer endFrame];
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

static void compare(Scene a, Scene b, const char *name, double radius, int step) {
    draw(a, shared);
    draw(b, full);
    int worst = 0, painted = 0;
    for (size_t i = 0; i < sizeof(shared); i++) {
        int d = abs(shared[i] - full[i]);
        worst = d > worst ? d : worst;
        painted += full[i] != 0;
    }
    // two layers of one shape, and stretched middles, are exact to the rounding of the GL
    if (worst > 2 || painted == 0) {
        printf("FAIL %s, radius %g, step %d: differs by %d, %d values drawn\n", name, radius, step, worst, painted);
        failures++;
    }
}

static int liveTextures(void) {
    int count = 0;
    for (GLuint name = 1; name < 4096; name++)
        count += glIsTexture(name) == GL_TRUE;
    return count;
}

static void expectTextures(int most, const char *what) {
    int count = liveTextures();
    if (count > most) {
        printf("FAIL %s: %d textures, at most %d expected\n", what, count, most);
        failures++;
    }
}

// What the renderer keeps for shadows stays small while they change and goes when they do.
static void checkTexturesKept(void) {
    const int before = liveTextures();
    @autoreleasepool {
        Scene own = makeScene(YES), plain = makeScene(NO);
        for (int i = 0; i < 100; i++) {
            [own.layer setBounds: CGRectMake(0, 0, 60 + i, 50)];
            [own.layer setShadowRadius: 3 + i % 17];
            draw(own, shared);
        }
        // one for each of the two layers, and three that making them reuses
        expectTextures(before + 5, "a shadow changing every frame");
        for (int i = 0; i < 100; i++) {
            [plain.layer setBounds: CGRectMake(0, 0, 50, 40)];
            [plain.layer setShadowRadius: 1 + i * 0.25];
            draw(plain, shared);
        }
        // shared textures stay a few frames
        expectTextures(before + 5 + 10, "a shared shadow changing every frame");
        for (Scene *scene = &own; scene != NULL; scene = scene == &own ? &plain : NULL) {
            [scene->layer setShadowOpacity: 0];
            [scene->twin removeFromSuperlayer];
            for (int i = 0; i < 70; i++)
                draw(*scene, shared);
        }
        expectTextures(before, "no shadow left");
        [own.layer setShadowOpacity: 1];
        draw(own, shared);
        [own.renderer setLayer: nil];
        expectTextures(before, "the layer tree taken away");
    }
}

int main(void) {
    @autoreleasepool {
        CGLPixelFormatAttribute attributes[] = {0};
        CGLPixelFormatObj format = NULL;
        GLint count = 0;
        GLuint framebuffer, renderbuffer;
        CGLChoosePixelFormat(attributes, &format, &count);
        CGLCreateContext(format, NULL, &context);
        CGLReleasePixelFormat(format);
        CGLSetCurrentContext(context);
        glGenFramebuffers(1, &framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        glGenRenderbuffers(1, &renderbuffer);
        glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIZE, SIZE);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
        glViewport(0, 0, SIZE, SIZE);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glOrtho(0, SIZE, 0, SIZE, -1, 1);
        glMatrixMode(GL_MODELVIEW);
        [CATransaction setDisableActions: YES];

        checkTexturesKept();

        const double radii[] = {0, 0.5, 3, 5, 8, 10, 20, 40};
        const CGSize sizes[] = {{60, 40}, {220, 200}, {211.3, 187.7}, {230, 36}, {33, 215}, {180, 180}};
        for (unsigned r = 0; r < sizeof(radii) / sizeof(radii[0]); r++) {
            @autoreleasepool {
                Scene a = makeScene(NO), b = makeScene(YES);
                for (int i = 0; i < 36; i++) {
                    CGSize size = sizes[i % 6];
                    for (Scene *scene = &a; scene != NULL; scene = scene == &a ? &b : NULL) {
                        CALayer *layer = scene->layer;
                        [layer setShadowRadius: radii[r]];
                        [scene->twin setShadowRadius: radii[r]];
                        [layer setFrame: CGRectMake(20.25, 30, size.width, size.height)];
                        [scene->twin setFrame: CGRectMake(70, 90, size.width, size.height)];
                        for (CALayer *each in [NSArray arrayWithObjects: layer, scene->twin, nil]) {
                            [each setCornerRadius: i / 6 == 1 || i / 6 == 2 || i / 6 == 3 ? 13.5 : 0];
                            [each setCornerCurve: i / 6 == 2 ? kCACornerCurveContinuous : kCACornerCurveCircular];
                            [each setMaskedCorners: i / 6 == 3 ? (kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner) : 15];
                            [each setBorderWidth: i / 6 == 4 ? 4.5 : 0];
                            CGColorRef color = CGColorCreateGenericRGB(0.2, 0.9, 0.9, i / 6 == 5 ? 0.6 : 1);
                            [each setBackgroundColor: color];
                            CGColorRelease(color);
                        }
                    }
                    compare(a, b, "shape", radii[r], i);
                }
            }
        }
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
