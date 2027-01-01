/* Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * Random changes to random layer trees: transforms, 3D, shadows, masks, rounded clipping, opacity groups, blurred
 * layers, backdrop blurs, replicators, transitions, animations, removed and reordered layers. After each change one
 * renderer draws only what changed over its last picture, and another one draws the whole tree at the same time.
 * The pictures have to be the same, pixel for pixel.
 *
 * Usage: quartzcore-partial-frames [first seed [trees [changes per tree]]]. Needs a display server.
 */
#define GL_GLEXT_PROTOTYPES 1
#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <OpenGL/glext.h>
#import <QuartzCore/QuartzCore.h>
#import "../QuartzCore/CABackdropLayer.h"
#import "../QuartzCore/CAFilter.h"

#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface CARenderer (PartialFrames)
- (CGRect) _prepareFrameInRect: (CGRect) rect pixelsPerPoint: (CGFloat) pixelsPerPoint;
- (CGRect) _spreadThroughBackdrops: (CGRect) rect;
- (void) _renderPreparedRect: (CGRect) rect;
- (void) _skipPreparedFrame;
@end

enum { Width = 320, Height = 240, MaxLayers = 60 };
static uint8_t partial[Width * Height * 4], whole[sizeof(partial)];
static GLuint framebuffers[2];
static CGLContextObj context;
static CGImageRef pictures[2];
static unsigned long long state;
static double now;

static void expect(BOOL passed, const char *reason) {
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", reason);
        exit(1);
    }
}

static unsigned below(unsigned count) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return (unsigned) (state >> 33) % count;
}

static double between(double low, double high) {
    return low + (high - low) * below(10001) / 10000;
}

static BOOL chance(unsigned percent) {
    return below(100) < percent;
}

static CGColorRef newColor(void) {
    return CGColorCreateGenericRGB(between(0, 1), between(0, 1), between(0, 1), chance(70) ? 1 : between(0.2, 1));
}

static CGImageRef newPicture(int kind) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(NULL, 32, 32, 8, 128, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGContextSetRGBFillColor(bitmap, kind, 0.5, 1 - kind, 1);
    CGContextFillRect(bitmap, CGRectMake(0, 0, 20, 32));
    CGContextSetRGBFillColor(bitmap, 1, 1, kind, 0.5);
    CGContextFillEllipseInRect(bitmap, CGRectMake(8, 8, 22, 22));
    CGImageRef image = CGBitmapContextCreateImage(bitmap);
    CGContextRelease(bitmap);
    return image;
}

static void setTransform(CALayer *layer) {
    CATransform3D transform = CATransform3DIdentity;
    switch (below(6)) {
    case 0: transform = CATransform3DMakeRotation(between(-2, 2), 0, 0, 1); break;
    case 1: transform = CATransform3DMakeScale(between(0.4, 1.6), between(-1.2, 1.4), 1); break;
    case 2: transform = CATransform3DMakeTranslation(between(-30, 30), between(-30, 30), between(-5, 5)); break;
    case 3:
        transform.m34 = -1 / between(200, 600);
        transform = CATransform3DRotate(transform, between(-1, 1), 0.3, 1, 0);
        break;
    default: break;
    }
    layer.transform = transform;
}

static NSArray *blurs(BOOL backdrop) {
    if (backdrop) {
        CAFilter *filter = [CAFilter filterWithType: kCAFilterGaussianBlur];
        [filter setValue: [NSNumber numberWithDouble: between(1, 16)] forKey: kCAFilterInputRadius];
        return [NSArray arrayWithObject: filter];
    }
    CIFilter *filter = [CIFilter filterWithName: @"CIGaussianBlur"];
    if (filter == nil)
        return nil;
    [filter setValue: [NSNumber numberWithDouble: between(0.5, 6)] forKey: @"inputRadius"];
    return [NSArray arrayWithObject: filter];
}

static CALayer *plainLayer(void) {
    CALayer *layer = [CALayer layer];
    CGColorRef color = newColor();
    layer.bounds = CGRectMake(chance(20) ? between(-10, 10) : 0, 0, floor(between(4, 110)), between(4, 90));
    layer.position = CGPointMake(between(-20, 200), between(-20, 160));
    layer.backgroundColor = color;
    CGColorRelease(color);
    return layer;
}

static void change(CALayer *layer, unsigned what) {
    CGColorRef color = newColor();
    switch (what) {
    case 0: case 1: layer.position = CGPointMake(layer.position.x + between(-25, 25), layer.position.y + between(-25, 25)); break;
    case 2: layer.bounds = CGRectMake(layer.bounds.origin.x, 0, between(2, 130), between(2, 100)); break;
    case 3: case 4: layer.backgroundColor = color; break;
    case 5: layer.opacity = chance(50) ? 1 : between(0, 1); break;
    case 6: layer.hidden = !layer.hidden; break;
    case 7: setTransform(layer); break;
    case 8: layer.cornerRadius = chance(40) ? 0 : between(2, 25); break;
    case 9: layer.masksToBounds = !layer.masksToBounds; break;
    case 10:
        layer.shadowColor = color;
        layer.shadowOpacity = chance(40) ? 0 : between(0.2, 1);
        layer.shadowRadius = between(0, 8);
        layer.shadowOffset = CGSizeMake(between(-10, 10), between(-10, 10));
        break;
    case 11: layer.borderColor = color; layer.borderWidth = chance(40) ? 0 : between(1, 6); break;
    case 12: layer.contents = chance(30) ? nil : (id) pictures[below(2)]; break;
    case 13:
        if (layer.mask != nil) {
            if (chance(50))
                layer.mask = nil;
            else
                layer.mask.position = CGPointMake(between(0, 80), between(0, 60));
        } else {
            CALayer *mask = plainLayer();
            mask.position = CGPointMake(between(0, 80), between(0, 60));
            mask.cornerRadius = 8;
            layer.mask = mask;
        }
        break;
    case 14: {
        CATransform3D transform = CATransform3DIdentity;
        if (chance(60)) {
            if (chance(40))
                transform.m34 = -1.0 / 400;
            transform = CATransform3DRotate(transform, between(-0.6, 0.6), chance(50), chance(50), 1);
        }
        layer.sublayerTransform = transform;
        break;
    }
    case 15: layer.zPosition = chance(50) ? 0 : between(-3, 3); break;
    case 16: {
        CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath: chance(50) ? @"opacity" : @"transform.translation.x"];
        animation.fromValue = [NSNumber numberWithInt: 0];
        animation.toValue = [NSNumber numberWithInt: 1 + ([animation.keyPath length] > 8 ? 20 : 0)];
        animation.duration = between(0.02, 0.3);
        animation.beginTime = now + (chance(30) ? between(0, 0.2) : 0);
        animation.autoreverses = chance(30);
        [layer addAnimation: animation forKey: @"move"];
        break;
    }
    case 17: {
        CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath: @"opacity"];
        animation.values = [NSArray arrayWithObjects: [NSNumber numberWithInt: 1], [NSNumber numberWithInt: 0], nil];
        animation.calculationMode = kCAAnimationDiscrete;
        animation.beginTime = now;
        animation.duration = 0.12;
        animation.repeatCount = chance(50) ? HUGE_VALF : 3;
        [layer addAnimation: animation forKey: @"blink"];
        break;
    }
    case 18: [layer removeAllAnimations]; break;
    case 19:
        if ([layer isKindOfClass: [CABackdropLayer class]])
            layer.backgroundFilters = chance(20) ? nil : blurs(YES);
        else if (chance(40))
            layer.filters = [layer.filters count] > 0 ? nil : blurs(NO);
        break;
    case 20:
        if (chance(30)) {
            CATransition *transition = [CATransition animation];
            transition.type = chance(50) ? kCATransitionFade : kCATransitionPush;
            transition.beginTime = now;
            transition.duration = 0.08;
            [layer addAnimation: transition forKey: kCATransition];
            layer.backgroundColor = color;
        }
        break;
    case 21:
        if ([layer isKindOfClass: [CAReplicatorLayer class]]) {
            ((CAReplicatorLayer *) layer).instanceCount = 1 + below(4);
            ((CAReplicatorLayer *) layer).instanceTransform = CATransform3DMakeTranslation(between(-30, 30), between(-30, 30), 0);
        } else {
            layer.anchorPoint = CGPointMake(between(0, 1), between(0, 1));
        }
        break;
    case 22: layer.geometryFlipped = !layer.geometryFlipped; break;
    case 23: layer.contentsGravity = chance(50) ? kCAGravityResize : kCAGravityCenter; break;
    case 24: layer.allowsGroupOpacity = !layer.allowsGroupOpacity; break;
    }
    CGColorRelease(color);
}
enum { Changes = 25 };

static CALayer *newLayer(void) {
    CALayer *layer;
    unsigned kind = below(20);
    if (kind == 0) {
        layer = [CABackdropLayer layer];
        layer.backgroundFilters = blurs(YES);
        layer.bounds = CGRectMake(0, 0, between(20, 100), between(20, 80));
        layer.position = CGPointMake(between(0, 200), between(0, 160));
    } else if (kind == 1) {
        CAReplicatorLayer *replicator = [CAReplicatorLayer layer];
        replicator.bounds = CGRectMake(0, 0, 50, 40);
        replicator.position = CGPointMake(between(0, 200), between(0, 160));
        replicator.instanceCount = 3;
        replicator.instanceTransform = CATransform3DMakeTranslation(18, 11, 0);
        layer = replicator;
    } else if (kind == 2) {
        CAGradientLayer *gradient = [CAGradientLayer layer];
        CGColorRef a = newColor(), b = newColor();
        gradient.colors = [NSArray arrayWithObjects: (id) a, (id) b, nil];
        CGColorRelease(a);
        CGColorRelease(b);
        gradient.bounds = CGRectMake(0, 0, 60, 40);
        gradient.position = CGPointMake(between(0, 200), between(0, 160));
        layer = gradient;
    } else {
        layer = plainLayer();
    }
    for (int i = below(4); i > 0; i--)
        change(layer, below(16));
    return layer;
}

static void collect(CALayer *layer, NSMutableArray *all) {
    [all addObject: layer];
    for (CALayer *child in layer.sublayers)
        collect(child, all);
}

static BOOL isInside(CALayer *layer, CALayer *tree) {
    for (; layer != nil; layer = layer.superlayer)
        if (layer == tree)
            return YES;
    return NO;
}

static void changeTree(CALayer *root) {
    NSMutableArray *all = [NSMutableArray array];
    collect(root, all);
    unsigned count = [all count];
    CALayer *layer = [all objectAtIndex: below(count)], *other = [all objectAtIndex: below(count)];
    unsigned kind = below(20);

    if (kind < 2 && count < MaxLayers)
        [layer addSublayer: newLayer()];
    else if (kind == 2 && layer != root)
        [layer removeFromSuperlayer];
    else if (kind == 3 && layer != root)
        [layer.superlayer insertSublayer: layer atIndex: below([layer.superlayer.sublayers count])];
    else if (kind == 4 && layer != root && !isInside(other, layer))
        [other addSublayer: layer];
    else if (layer != root)
        change(layer, below(Changes));
}

static CGRect drawn; // the part, or all

static void draw(CARenderer *renderer, GLuint framebuffer, uint8_t *pixels, BOOL onlyChanges, unsigned *parts) {
    const CGRect all = CGRectMake(0, 0, Width, Height);
    glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
    glViewport(0, 0, Width, Height);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, Width, 0, Height, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    [renderer beginFrameAtTime: now timeStamp: NULL];
    if (!onlyChanges) {
        [renderer render];
    } else {
        CGRect rect = [renderer _spreadThroughBackdrops: [renderer _prepareFrameInRect: all pixelsPerPoint: 1]];
        drawn = rect;
        if (CGRectIsInfinite(rect)) {
            [renderer render];
        } else {
            rect = CGRectIntersection(CGRectInset(CGRectIntegral(rect), -2, -2), all);
            if (CGRectIsEmpty(rect)) {
                [renderer _skipPreparedFrame];
                parts[1]++;
            } else {
                glEnable(GL_SCISSOR_TEST);
                glScissor(rect.origin.x, rect.origin.y, rect.size.width, rect.size.height);
                [renderer _renderPreparedRect: CGRectInset(rect, -1, -1)];
                glDisable(GL_SCISSOR_TEST);
                parts[0]++;
            }
        }
    }
    [renderer endFrame];
    expect(glGetError() == GL_NO_ERROR, "no OpenGL error");
    glReadPixels(0, 0, Width, Height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
}

// A context for each tree: the programs of a renderer stay in its context.
static void makeContext(void) {
    CGLPixelFormatAttribute attributes[] = {0};
    CGLPixelFormatObj format = NULL;
    GLint screens = 0;
    expect(CGLChoosePixelFormat(attributes, &format, &screens) == kCGLNoError && format != NULL, "pixel format");
    expect(CGLCreateContext(format, NULL, &context) == kCGLNoError && CGLSetCurrentContext(context) == kCGLNoError, "context");
    CGLReleasePixelFormat(format);
    glGenFramebuffers(2, framebuffers);
    for (int i = 0; i < 2; i++) {
        GLuint buffer;
        glGenRenderbuffers(1, &buffer);
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffers[i]);
        glBindRenderbuffer(GL_RENDERBUFFER, buffer);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, Width, Height);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, buffer);
        expect(glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE, "framebuffer");
    }
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    unsigned seed = argc > 1 ? atoi(argv[1]) : 1, trees = argc > 2 ? atoi(argv[2]) : 10, steps = argc > 3 ? atoi(argv[3]) : 100;
    for (int i = 0; i < 2; i++)
        pictures[i] = newPicture(i);

    unsigned parts[2] = {0, 0}, frames = 0, failures = 0;
    for (unsigned tree = 0; tree < trees; tree++) {
        NSAutoreleasePool *treePool = [NSAutoreleasePool new];
        state = (seed + tree) * 7919ULL + 17;
        makeContext();
        now = CACurrentMediaTime();
        CALayer *root = [CALayer layer];
        root.frame = CGRectMake(0, 0, Width, Height);
        CGColorRef gray = CGColorCreateGenericRGB(0.8, 0.8, 0.8, 1);
        root.backgroundColor = gray;
        CGColorRelease(gray);
        for (int i = 0; i < 12; i++) {
            CALayer *layer = newLayer();
            [root addSublayer: layer];
            for (int k = below(3); k > 0; k--)
                [layer addSublayer: newLayer()];
        }
        CARenderer *renderer = [[CARenderer rendererWithCGLContext: context options: nil] retain];
        renderer.layer = root;
        CARenderer *reference = nil;
        for (unsigned step = 0; step < steps; step++) {
            NSAutoreleasePool *stepPool = [NSAutoreleasePool new];
            // Every fourth tree has implicit animations too.
            [CATransaction setDisableActions: (seed + tree) % 4 != 3];
            if (step > 0)
                for (int i = 1 + (chance(20) ? below(4) : 0); i > 0; i--)
                    changeTree(root);
            [CATransaction flush];
            now += 1.0 / 60;
            draw(renderer, framebuffers[0], partial, YES, parts);
            if (step % 8 == 0) {
                reference.layer = nil;
                [reference release];
                reference = [[CARenderer rendererWithCGLContext: context options: nil] retain];
                reference.layer = root;
            }
            draw(reference, framebuffers[1], whole, NO, NULL);
            frames++;
            if (memcmp(partial, whole, sizeof(partial)) != 0) {
                int left = Width, right = -1, top = -1, bottom = Height, count = 0, most = 0;
                for (int i = 0; i < Width * Height * 4; i++) {
                    if (partial[i] == whole[i])
                        continue;
                    int x = i / 4 % Width, y = i / 4 / Width;
                    left = MIN(left, x), right = MAX(right, x), bottom = MIN(bottom, y), top = MAX(top, y);
                    count++;
                    most = MAX(most, abs(partial[i] - whole[i]));
                }
                fprintf(stderr, "FAIL: tree %u, change %u: %d values differ by up to %d in %d..%d, %d..%d; "
                        "changed: %g, %g, %gx%g\n", seed + tree, step,
                        count, most, left, right, bottom, top, drawn.origin.x, drawn.origin.y, drawn.size.width, drawn.size.height);
                failures++;
                [stepPool drain];
                break;
            }
            [stepPool drain];
        }
        renderer.layer = nil;
        reference.layer = nil;
        [renderer release];
        [reference release];
        CGLSetCurrentContext(NULL);
        CGLReleaseContext(context);
        [treePool drain];
    }
    printf("%u frames, %u of them in part and %u not at all, %u trees differ\n", frames, parts[0], parts[1], failures);
    expect(failures > 0 || trees * steps < 100 || parts[0] > frames / 4, "frames are drawn in part");
    [pool drain];
    return failures > 0;
}
