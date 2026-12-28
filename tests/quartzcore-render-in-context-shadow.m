// Copyright (C) 2026 Darling contributors
//
// -[CALayer renderInContext:] draws the shadow of a layer: cast by all that the
// layer draws, with its sublayers and its opacity, clipped by masksToBounds, and
// moved and scaled by the transforms in the layer tree, but not by the one the
// context came with. No window is needed.
// The expected values were measured on macOS 26.7.3.
// clang -framework Foundation -framework QuartzCore -framework CoreGraphics
// Exit status: the number of failed scenes.
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { Side = 120, Points = 12, Tolerance = 4 };

static uint8_t pixels[Side * Side * 4];
static int failures;
static CALayer *root, *layer;

@interface RaisingLayer : CALayer
@end

@implementation RaisingLayer
- (void) renderInContext: (CGContextRef) context {
    [NSException raise: NSGenericException format: @"not drawn"];
}
@end

static CGColorRef gray(CGFloat white, CGFloat alpha) {
    return (CGColorRef) [(id) CGColorCreateGenericRGB(white, white, white, alpha) autorelease];
}

static CALayer *box(CGFloat x, CGFloat y, CGFloat width, CGFloat height, CGFloat alpha) {
    CALayer *result = [CALayer layer];
    result.frame = CGRectMake(x, y, width, height);
    if (alpha > 0)
        result.backgroundColor = gray(1, alpha);
    return result;
}

// A white square from 40 to 80 with a black shadow 16 to the right and 4 up.
static void begin(CGFloat alpha) {
    root = box(0, 0, Side, Side, 0);
    layer = box(40, 40, 40, 40, alpha);
    layer.shadowOpacity = 1;
    layer.shadowRadius = 0;
    layer.shadowOffset = CGSizeMake(16, 4);
    [root addSublayer: layer];
}

// Compares alpha and red at some points: 8 on the row y = 60, 4 on the column x = 60.
static void render(const char *what, CGFloat scaleX, CGFloat scaleY, const int expected[Points][2]) {
    static const int where[Points][2] = {{36, 60}, {42, 60}, {50, 60}, {58, 60}, {70, 60}, {82, 60},
                                         {86, 60}, {97, 60}, {60, 32}, {60, 38}, {60, 82}, {60, 90}};
    memset(pixels, 0, sizeof(pixels));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, Side, Side, 8, Side * 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    if (scaleY < 0)
        CGContextTranslateCTM(context, 0, Side);
    CGContextScaleCTM(context, scaleX, scaleY);
    @try {
        [root renderInContext: context];
    } @catch (NSException *exception) {
        printf("     raised: %s\n", [[exception reason] UTF8String]);
    }
    CGContextRelease(context);
    CGColorSpaceRelease(space);

    BOOL ok = YES;
    char seen[256] = "";
    for (int i = 0; i < Points; i++) {
        const uint8_t *pixel = pixels + 4 * ((Side - 1 - where[i][1]) * Side + where[i][0]);
        ok = ok && abs(pixel[3] - expected[i][0]) <= Tolerance && abs(pixel[0] - expected[i][1]) <= Tolerance;
        snprintf(seen + strlen(seen), sizeof(seen) - strlen(seen), "{%d, %d}, ", pixel[3], pixel[0]);
    }
    printf("%s %s: %s\n", ok ? "ok  " : "FAIL", what, seen);
    if (!ok)
        failures++;
}

#define EXPECT(what, ...) render(what, 1, 1, (const int[Points][2]) {__VA_ARGS__})

static volatile BOOL stop;

static void *changeShadowColor(void *argument) {
    while (!stop) {
        @autoreleasepool {
            [CATransaction begin];
            layer.shadowColor = NULL;
            [CATransaction commit];
            [CATransaction begin];
            layer.shadowColor = gray(0, 1);
            [CATransaction commit];
        }
    }
    return NULL;
}

int main(void) {
    @autoreleasepool {
        begin(1);
        EXPECT("background",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {255, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0});

        begin(1);
        render("flipped context", 1, -1, (const int[Points][2]) {
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {255, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0}});

        begin(0.5);
        EXPECT("translucent background",
               {0, 0}, {128, 128}, {128, 128}, {192, 128},
               {192, 128}, {128, 0}, {128, 0}, {0, 0},
               {0, 0}, {0, 0}, {128, 0}, {0, 0});

        begin(1);
        layer.opacity = 0.5;
        layer.shadowOpacity = 0.5;
        EXPECT("opacity",
               {0, 0}, {128, 128}, {128, 128}, {160, 128},
               {160, 128}, {64, 0}, {64, 0}, {0, 0},
               {0, 0}, {0, 0}, {64, 0}, {0, 0});

        begin(1);
        layer.shadowColor = gray(1, 0.5);
        layer.shadowOpacity = 0.5;
        EXPECT("shadow colour",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {64, 64}, {64, 64}, {0, 0},
               {0, 0}, {0, 0}, {64, 64}, {0, 0});

        begin(1);
        layer.shadowColor = NULL;
        EXPECT("no shadow colour",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {0, 0}, {0, 0});

        begin(0);
        layer.borderWidth = 4;
        layer.borderColor = gray(1, 1);
        EXPECT("border",
               {0, 0}, {255, 255}, {0, 0}, {255, 0},
               {0, 0}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0});

        begin(0);
        [layer addSublayer: box(10, 0, 10, 40, 1)];
        EXPECT("sublayers only",
               {0, 0}, {0, 0}, {255, 255}, {255, 255},
               {255, 0}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {0, 0}, {0, 0});

        begin(0.5);
        [layer addSublayer: box(-10, 0, 20, 40, 1)];
        EXPECT("background and sublayer outside",
               {255, 255}, {255, 255}, {255, 128}, {255, 128},
               {192, 128}, {128, 0}, {128, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0});

        begin(1);
        CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, 10, 10), NULL);
        layer.shadowPath = path;
        CGPathRelease(path);
        EXPECT("shadowPath",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {255, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0});

        begin(0.5);
        layer.masksToBounds = YES;
        EXPECT("masksToBounds",
               {0, 0}, {128, 128}, {128, 128}, {192, 128},
               {192, 128}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {0, 0}, {0, 0});

        begin(0);
        [layer addSublayer: box(0, 0, 20, 40, 1)];
        layer.shadowOffset = CGSizeMake(0, 16);
        [layer.sublayers[0] setShadowOpacity: 1];
        [layer.sublayers[0] setShadowRadius: 0];
        [layer.sublayers[0] setShadowOffset: CGSizeMake(10, 0)];
        EXPECT("shadows of layer and sublayer",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {0, 0}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {255, 0});

        begin(1);
        layer.geometryFlipped = YES;
        EXPECT("flipped layer",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {255, 0}, {0, 0},
               {0, 0}, {255, 0}, {0, 0}, {0, 0});

        begin(1);
        layer.transform = CATransform3DMakeRotation(M_PI_2, 0, 0, 1);
        EXPECT("turned layer",
               {255, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {255, 0});

        begin(1);
        layer.transform = CATransform3DMakeScale(0.5, 0.5, 1);
        EXPECT("scaled layer",
               {0, 0}, {0, 0}, {255, 255}, {255, 255},
               {255, 0}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {0, 0}, {0, 0});

        begin(1);
        root.sublayerTransform = CATransform3DMakeRotation(M_PI_2, 0, 0, 1);
        EXPECT("turned by sublayerTransform",
               {255, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {0, 0}, {0, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {255, 0});

        begin(1);
        layer.shadowRadius = 5;
        EXPECT("radius",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {252, 0}, {96, 0},
               {0, 0}, {26, 0}, {131, 0}, {17, 0});

        begin(1);
        layer.bounds = CGRectMake(0, 0, 80, 80);
        layer.transform = CATransform3DMakeScale(0.5, 0.5, 1);
        layer.shadowOffset = CGSizeZero;
        layer.shadowRadius = 8;
        EXPECT("radius in a scaled layer",
               {46, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {66, 0}, {9, 0}, {0, 0},
               {4, 0}, {89, 0}, {66, 0}, {0, 0});

        // The next context can have the address of the one that was drawn into here.
        begin(1);
        [root addSublayer: [RaisingLayer layer]];
        EXPECT("a sublayer that raises",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {255, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0});

        begin(1);
        layer.frame = CGRectMake(80, 80, 80, 80);
        layer.shadowOffset = CGSizeZero;
        layer.shadowRadius = 8;
        render("radius in a scaled context", 0.5, 0.5, (const int[Points][2]) {
               {83, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {95, 0}, {50, 0}, {0, 0},
               {41, 0}, {108, 0}, {95, 0}, {20, 0}});

        // Another thread sets and removes the colour meanwhile: this must not crash.
        begin(1);
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef small = CGBitmapContextCreate(NULL, 8, 8, 8, 32, space,
                                                   (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        pthread_t thread;
        pthread_create(&thread, NULL, changeShadowColor, NULL);
        for (int i = 0; i < 100000; i++)
            [root renderInContext: small];
        stop = YES;
        pthread_join(thread, NULL);
        CGContextRelease(small);
        CGColorSpaceRelease(space);
        layer.shadowColor = gray(0, 1);
        EXPECT("after changes on another thread",
               {0, 0}, {255, 255}, {255, 255}, {255, 255},
               {255, 255}, {255, 0}, {255, 0}, {0, 0},
               {0, 0}, {0, 0}, {255, 0}, {0, 0});
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures;
}
