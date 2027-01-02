// CFLAGS: -framework Foundation -framework AppKit -framework OpenGL
// Tests NSOpenGLContext CGL forwards:
// -currentVirtualScreen, -setCurrentVirtualScreen:, and -copyAttributesFromContext:withMask:.
// Note: Darling only exposes virtual screen 0, so the virtual-screen checks confirm
// clean forwarding without NSUnimplementedMethod() logs rather than switching screens;
// the copyAttributesFromContext:withMask: checks fail before the fix.
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#include <math.h>
#include <stdio.h>

static int failures = 0;

static void check(int cond, const char *label) {
    if (cond) {
        printf("PASS: %s\n", label);
    } else {
        printf("FAIL: %s\n", label);
        failures++;
    }
}

static int colorNear(const GLfloat c[4], GLfloat r, GLfloat g, GLfloat b, GLfloat a) {
    return fabsf(c[0] - r) < 1e-4f && fabsf(c[1] - g) < 1e-4f &&
           fabsf(c[2] - b) < 1e-4f && fabsf(c[3] - a) < 1e-4f;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSOpenGLPixelFormatAttribute attrs[] = {
        NSOpenGLPFAColorSize, 24,
        NSOpenGLPFAAlphaSize, 8,
        0
    };
    NSOpenGLPixelFormat *pf = [[NSOpenGLPixelFormat alloc] initWithAttributes: attrs];
    check(pf != nil, "pixel format created");
    if (pf == nil) {
        [pool drain];
        return 1;
    }

    NSOpenGLContext *src = [[NSOpenGLContext alloc] initWithFormat: pf shareContext: nil];
    NSOpenGLContext *dst = [[NSOpenGLContext alloc] initWithFormat: pf shareContext: nil];
    check(src != nil && dst != nil, "created two NSOpenGLContexts");

    if (src != nil && dst != nil) {
        check([src currentVirtualScreen] == 0, "currentVirtualScreen returns 0 on valid context");
        [src setCurrentVirtualScreen: 0];
        check([src currentVirtualScreen] == 0, "setCurrentVirtualScreen:0 keeps screen 0");
        [src setCurrentVirtualScreen: 99];
        check([src currentVirtualScreen] == 0, "setCurrentVirtualScreen:99 fails cleanly and keeps screen 0");

        [src makeCurrentContext];
        glClearColor(0.25f, 0.5f, 0.75f, 1.0f);

        [dst makeCurrentContext];
        glClearColor(0.0f, 0.0f, 0.0f, 1.0f);

        GLfloat before[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, before);
        check(colorNear(before, 0.0f, 0.0f, 0.0f, 1.0f), "dst clear color starts at (0,0,0,1)");

        [dst copyAttributesFromContext: nil withMask: GL_COLOR_BUFFER_BIT];
        GLfloat afterNil[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, afterNil);
        check(colorNear(afterNil, 0.0f, 0.0f, 0.0f, 1.0f),
              "copyAttributesFromContext:nil is a safe no-op");

        [dst copyAttributesFromContext: src withMask: 0];
        GLfloat afterZero[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, afterZero);
        check(colorNear(afterZero, 0.0f, 0.0f, 0.0f, 1.0f),
              "copyAttributesFromContext with mask 0 copies nothing");

#if __LP64__
        [dst copyAttributesFromContext: src withMask: (1UL << 32) | GL_COLOR_BUFFER_BIT];
        GLfloat afterHigh[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, afterHigh);
        check(colorNear(afterHigh, 0.0f, 0.0f, 0.0f, 1.0f),
              "copyAttributesFromContext rejects out-of-range high-bit mask");
#endif

        [dst copyAttributesFromContext: src withMask: GL_COLOR_BUFFER_BIT];
        check([NSOpenGLContext currentContext] == dst,
              "copyAttributesFromContext preserves current context (dst)");
        GLfloat after[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, after);
        check(colorNear(after, 0.25f, 0.5f, 0.75f, 1.0f),
              "copyAttributesFromContext copies GL_COLOR_BUFFER_BIT clear color");

        // Verify copying while src is current preserves src and updates dst
        [src makeCurrentContext];
        glClearColor(0.1f, 0.2f, 0.3f, 0.4f);
        [dst copyAttributesFromContext: src withMask: (unsigned long) -1];
        check([NSOpenGLContext currentContext] == src,
              "copyAttributesFromContext preserves current context (src)");
        [dst makeCurrentContext];
        GLfloat afterAll[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, afterAll);
        check(colorNear(afterAll, 0.1f, 0.2f, 0.3f, 0.4f),
              "copyAttributesFromContext accepts (unsigned long)-1 as all-bits mask");

        [dst copyAttributesFromContext: dst withMask: GL_ALL_ATTRIB_BITS];
        GLfloat afterSelf[4] = { -1, -1, -1, -1 };
        glGetFloatv(GL_COLOR_CLEAR_VALUE, afterSelf);
        check(colorNear(afterSelf, 0.1f, 0.2f, 0.3f, 0.4f),
              "copyAttributesFromContext from self is safe");

        [NSOpenGLContext clearCurrentContext];
    }

    [dst release];
    [src release];
    [pf release];
    [pool drain];

    if (failures > 0) {
        printf("TOTAL FAILURES: %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
