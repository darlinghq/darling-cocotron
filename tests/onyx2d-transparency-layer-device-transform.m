// Copyright (C) 2026 Lubos Dolezel
//
// A transparency layer is composited where its content was drawn, also in a context whose device transform has a scale
// or an offset besides the flip, like the one of a window on a scaled display or with a frame in its surface. The same
// goes for the group a shadow is painted for, and the offset of the shadow is in units of the base space.
#import <Foundation/Foundation.h>
#import <Onyx2D/O2Context_builtin_FT.h>
#import <Onyx2D/O2Surface.h>
#include <stdio.h>
#include <string.h>

enum { W = 80, H = 60 };
static unsigned char pixels[W * H * 4];
static int failures;

@interface ScaledContext : O2Context_builtin_FT
- (id) initWithSurface: (O2Surface *) surface scale: (O2Float) scale border: (O2Float) border;
@end

@implementation ScaledContext
- (id) initWithSurface: (O2Surface *) surface scale: (O2Float) scale border: (O2Float) border {
    if ((self = [super initWithSurface: surface flipped: NO]) != nil) {
        _userToDeviceTransform = O2AffineTransformMake(scale, 0, 0, -scale, border * scale, H - border * scale);
        O2ContextSetCTM(self, O2AffineTransformIdentity);
    }
    return self;
}
@end

// Exactly the pixels of the rectangle are painted (rows counted from the top).
static void check(const char *what, O2Float scale, int left, int top, int width, int height) {
    int wrong = 0;

    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            wrong += (pixels[(y * W + x) * 4 + 3] > 200) != (x >= left && x < left + width && y >= top && y < top + height);
    if (wrong != 0) {
        printf("FAIL %s, scale %g, left %d: %d pixels\n", what, (double) scale, left, wrong);
        failures++;
    }
    memset(pixels, 0, sizeof(pixels));
}

static void fillWithShadow(O2ContextRef context, O2ColorSpaceRef space, O2Float dx, O2Float dy) {
    O2Float components[4] = {0, 0, 0, 1};
    O2ColorRef black = O2ColorCreate(space, components);

    O2ContextSaveGState(context);
    O2ContextSetShadowWithColor(context, O2SizeMake(dx, dy), 0, black);
    O2ContextFillRect(context, O2RectMake(4, 3, 8, 5));
    O2ContextRestoreGState(context);
    O2ColorRelease(black);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    static const O2Float cases[][2] = {{1, 0}, {1, 6}, {2, 0}, {2, 6}};
    O2ColorSpaceRef space = O2ColorSpaceCreateDeviceRGB();

    for (int i = 0; i < 4; i++) {
        O2Float scale = cases[i][0], border = cases[i][1];
        O2Surface *surface = [[O2Surface alloc] initWithBytes: pixels
                                                        width: W
                                                       height: H
                                             bitsPerComponent: 8
                                                  bytesPerRow: W * 4
                                                   colorSpace: space
                                                   bitmapInfo: kO2ImageAlphaPremultipliedLast];
        ScaledContext *context = [[ScaledContext alloc] initWithSurface: surface scale: scale border: border];
        int left = (int) ((border + 4) * scale), top = (int) (H - (border + 3 + 5) * scale);
        int width = (int) (8 * scale), height = (int) (5 * scale);

        O2ContextSetRGBFillColor(context, 1, 0, 0, 1);
        O2ContextFillRect(context, O2RectMake(4, 3, 8, 5));
        check("without a layer", scale, left, top, width, height);

        O2ContextBeginTransparencyLayer(context, nil);
        O2ContextFillRect(context, O2RectMake(4, 3, 8, 5));
        O2ContextEndTransparencyLayer(context);
        check("in a layer", scale, left, top, width, height);

        O2ContextSaveGState(context);
        O2ContextTranslateCTM(context, 1, 1);
        O2ContextBeginTransparencyLayer(context, nil);
        O2ContextBeginTransparencyLayer(context, nil);
        O2ContextFillRect(context, O2RectMake(3, 2, 8, 5));
        O2ContextEndTransparencyLayer(context);
        O2ContextEndTransparencyLayer(context);
        O2ContextRestoreGState(context);
        check("in a layer of a layer", scale, left, top, width, height);

        // hard shadows that are right beside the rectangle and right above it
        fillWithShadow(context, space, 8, 0);
        check("with a shadow beside it", scale, left, top, 2 * width, height);
        fillWithShadow(context, space, 0, 5);
        check("with a shadow above it", scale, left, top - height, width, 2 * height);

        [context release];
        [surface release];
    }
    O2ColorSpaceRelease(space);
    [pool release];
    if (failures == 0)
        printf("PASS: onyx2d-transparency-layer-device-transform\n");
    return failures != 0;
}
