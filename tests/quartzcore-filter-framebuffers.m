// Copyright (C) 2026 Darling contributors
//
// A CARenderer that drew a layer with a filter leaves no framebuffer object and no reference to its context behind when
// it is released, whichever context is current then, and does not touch those of another context. Through public
// QuartzCore API into an offscreen framebuffer; passes on macOS 26.7.3.
#define GL_SILENCE_DEPRECATION 1
#define GL_GLEXT_PROTOTYPES 1
#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

enum { SIZE = 100, RENDERERS = 20, OWN = 64 };
static int failures;

static void expect(const char *name, int found, int expected) {
    printf("%s %s: %d, expected %d\n", found == expected ? "ok" : "FAIL", name, found, expected);
    failures += found != expected;
}

// The framebuffer objects of the current context.
static int framebuffers(void) {
    int count = 0;
    for (GLuint name = 1; name < 4096; name++)
        count += glIsFramebuffer(name) == GL_TRUE;
    return count;
}

// A context, made current, that draws into a renderbuffer.
static CGLContextObj newContext(void) {
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    CGLContextObj context = NULL;
    GLint count = 0;
    CGLChoosePixelFormat(attributes, &format, &count);
    CGLCreateContext(format, NULL, &context);
    CGLReleasePixelFormat(format);
    CGLSetCurrentContext(context);
    GLuint framebuffer, renderbuffer;
    glGenFramebuffers(1, &framebuffer);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glGenRenderbuffers(1, &renderbuffer);
    glBindRenderbuffer(GL_RENDERBUFFER, renderbuffer);
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, SIZE, SIZE);
    glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, renderbuffer);
    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    return context;
}

// A renderer that has drawn a blurred layer, and no shadow, in the context, which has to be current.
static CARenderer *newRendererAfterDrawing(CGLContextObj context) {
    CALayer *root = [CALayer layer], *layer = [CALayer layer];
    root.frame = CGRectMake(0, 0, SIZE, SIZE);
    layer.frame = CGRectMake(20, 20, 40, 40);
    CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
    layer.backgroundColor = white;
    CGColorRelease(white);
    CIFilter *blur = [CIFilter filterWithName: @"CIGaussianBlur"];
    [blur setValue: [NSNumber numberWithInt: 3] forKey: @"inputRadius"];
    layer.filters = [NSArray arrayWithObject: blur];
    [root addSublayer: layer];

    CARenderer *renderer = [[CARenderer rendererWithCGLContext: context options: nil] retain];
    renderer.layer = root;
    renderer.bounds = root.bounds;
    [CATransaction flush];
    [CATransaction setDisableActions: YES]; // of the transaction that the next change opens
    glClearColor(0, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    for (int frame = 0; frame < 3; frame++) {
        [renderer beginFrameAtTime: CACurrentMediaTime() timeStamp: NULL];
        if ([renderer respondsToSelector: @selector(addUpdateRect:)]) // macOS draws only what this names
            [renderer addUpdateRect: root.bounds];
        [renderer render];
        [renderer endFrame];
    }
    unsigned char outside[4];
    glReadPixels(18, 40, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, outside);
    if (outside[1] < 20) {
        failures++;
        printf("FAIL the layer is not blurred: %d beside it\n", outside[1]);
    }
    return renderer;
}

int main(void) {
    @autoreleasepool {
        [CATransaction setDisableActions: YES];
        CGLContextObj other = newContext();
        // Names that the framebuffers of the renderers have in their context, too.
        for (int i = 0; i < OWN; i++) {
            GLuint framebuffer;
            glGenFramebuffers(1, &framebuffer);
            glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        }
        int others = framebuffers();

        CGLContextObj context = newContext();
        // macOS keeps one reference after the first renderer, and no more after others.
        @autoreleasepool {
            [newRendererAfterDrawing(context) release];
        }
        int before = framebuffers();
        int references = CGLGetContextRetainCount(context);
        for (int i = 0; i < RENDERERS; i++) {
            @autoreleasepool {
                [newRendererAfterDrawing(context) release];
            }
        }
        expect("framebuffers left, own context current", framebuffers() - before, 0);
        expect("references to the context left", CGLGetContextRetainCount(context) - references, 0);

        before = framebuffers();
        for (int i = 0; i < RENDERERS; i++) {
            CARenderer *renderer;
            @autoreleasepool {
                CGLSetCurrentContext(context);
                renderer = newRendererAfterDrawing(context);
            }
            CGLSetCurrentContext(other);
            [renderer release];
            if (CGLGetCurrentContext() != other) {
                failures++;
                puts("FAIL another context is current after the release");
            }
        }
        expect("framebuffers of the other context", framebuffers(), others);
        CGLSetCurrentContext(context);
        expect("framebuffers left, other context current", framebuffers() - before, 0);
        expect("references to the context left", CGLGetContextRetainCount(context) - references, 0);

        // The owner lets go of the context first, before or after the renderer has drawn in it, and with it or the other
        // one current.
        for (int i = 0; i < RENDERERS; i++) {
            CGLContextObj gone = newContext();
            CARenderer *renderer;
            @autoreleasepool {
                renderer = i & 1 ? newRendererAfterDrawing(gone)
                                 : [[CARenderer rendererWithCGLContext: gone options: nil] retain];
            }
            if (i & 2)
                CGLSetCurrentContext(other);
            CGLReleaseContext(gone);
            [renderer release];
            if ((i & 2) && CGLGetCurrentContext() != other) {
                failures++;
                puts("FAIL another context is current after the release");
            }
            CGLSetCurrentContext(other);
        }
        expect("framebuffers of the other context, after contexts that went first", framebuffers(), others);
        expect("OpenGL error", glGetError(), GL_NO_ERROR);
    }
    puts(failures == 0 ? "PASS" : "FAILED");
    return failures != 0;
}
