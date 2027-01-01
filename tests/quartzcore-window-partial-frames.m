/* Copyright (C) 2026 Lubos Dolezel
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * The layers of a window: after each frame the back buffer has to hold the same pixels as a drawing of the whole tree by
 * a renderer of its own, though most frames draw only what changed. Small changes, then all that the layers do not
 * tell: a resized and a hidden view, a lost surface, another layer, other pixels behind the layers, in an IOSurface,
 * in a filter, an OpenGL and a Metal layer's frames, animations that start late. A frame of a small change must draw a small part.
 * A Metal layer, and a subclass of it, goes onto a surface of its own and back into the tree, which changes what the tree
 * draws in its place though the layer itself may not have changed.
 *
 * Usage: quartzcore-window-partial-frames [changes [seed]]. Exit 77: no window system.
 */
#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <OpenGL/OpenGL.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "../QuartzCore/CABackdropLayer.h"
#import "../QuartzCore/CAFilter.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

@interface CALayer (Frames)
- (id) _context;
@end
@interface NSObject (Frames)
- (CGLContextObj) glContext;
- (id) subwindow;
- (CGImageRef) createBackdropImage;
- (BOOL) _setBackdropImage: (CGImageRef) image;
- (void) _setClearsToTransparent: (BOOL) value;
@end

@interface Colored : NSView {
    @public CGFloat _red;
}
@end
@implementation Colored
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceRed: _red green: 0.6 blue: 0.3 alpha: 1] setFill];
    NSRectFill([self bounds]);
}
@end

@interface ClearingLayer : CAOpenGLLayer {
    @public CGFloat _green;
}
@end
@implementation ClearingLayer
- (void) drawInCGLContext: (CGLContextObj) context pixelFormat: (CGLPixelFormatObj) format forLayerTime: (CFTimeInterval) time
              displayTime: (const CVTimeStamp *) stamp {
    glClearColor(0.2, _green, 0.4, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    glFlush();
}
@end

@interface OwnMetalLayer : CAMetalLayer
@end
@implementation OwnMetalLayer
@end

static int failures;
static unsigned frames, compared, parts;
static double partArea, wholeArea;
static CALayer *root;
static double appears = INFINITY; // when an animation begins
static IMP originalRender, originalPart;
static unsigned long long state = 5;
static const char *doing = "first frame";

static unsigned below(unsigned count) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return (unsigned) (state >> 33) % count;
}

static double between(double low, double high) {
    return low + (high - low) * below(10001) / 10000;
}

static void drewPart(id self, SEL sel, CGRect rect) {
    ((void (*)(id, SEL, CGRect)) originalPart)(self, sel, rect);
    parts++;
    partArea = rect.size.width * rect.size.height;
}

static void compareFrame(id context, double began) {
    CGLContextObj previous = CGLGetCurrentContext();
    CGLSetCurrentContext([context glContext]);
    GLint viewport[4], matrixMode;
    glGetIntegerv(GL_VIEWPORT, viewport);
    glGetIntegerv(GL_MATRIX_MODE, &matrixMode);
    const int width = viewport[2], height = viewport[3];
    size_t length = (size_t) width * height * 4;
    uint8_t *shown = malloc(length), *wanted = malloc(length);
    glPixelStorei(GL_PACK_ALIGNMENT, 4);
    glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, shown);

    // Into the same buffer: blending may round differently in one of another format. The buffer has the same pixels after
    // it, or the test has failed.
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    CARenderer *renderer = [[CARenderer rendererWithCGLContext: [context glContext] options: nil] retain];
    CGImageRef backdrop = [[context subwindow] createBackdropImage];
    [renderer _setBackdropImage: backdrop];
    [renderer _setClearsToTransparent: YES];
    CGImageRelease(backdrop);
    renderer.layer = [context layer];
    [renderer render];
    glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, wanted);
    renderer.layer = nil;
    [renderer release];
    glMatrixMode(matrixMode);
    CGLSetCurrentContext(previous);

    if (began <= appears && CACurrentMediaTime() >= appears) { // the two may show different sides of it
        free(shown);
        free(wanted);
        return;
    }
    // The surface may have no alpha.
    int count = 0, most = 0, left = width, right = -1, bottom = height, top = -1;
    for (size_t i = 0; i < length; i++)
        if (i % 4 != 3 && shown[i] != wanted[i]) {
            int x = i / 4 % width, y = i / 4 / width;
            count++;
            most = MAX(most, abs(shown[i] - wanted[i]));
            left = MIN(left, x), right = MAX(right, x), bottom = MIN(bottom, y), top = MAX(top, y);
        }
    compared++;
    wholeArea = (double) width * height;
    if (count > 0 && failures++ < 10)
        fprintf(stderr, "FAIL (%s): frame %u of %dx%d: %d values differ by up to %d in %d..%d, %d..%d\n", doing, frames, width, height, count,
                most, left, right, bottom, top);
    free(shown);
    free(wanted);
}

static void drewTree(id self, SEL sel, CALayer *layer) {
    double began = CACurrentMediaTime();
    partArea = 0;
    ((void (*)(id, SEL, id)) originalRender)(self, sel, layer);
    if (root != nil && layer == root && [self glContext] != NULL) {
        frames++;
        compareFrame(self, began);
    }
}

// Changes are made without implicit animations, in a transaction that ends here.
static void run(double seconds) {
    [CATransaction commit];
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
        [pool drain];
    }
    [CATransaction begin];
    [CATransaction setDisableActions: YES];
}

// Until a frame was drawn
static BOOL frame(const char *what) {
    unsigned before = frames;
    doing = what;
    for (int i = 0; i < 100 && frames == before; i++)
        run(0.01);
    return frames > before;
}

static void need(BOOL passed, const char *what) {
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static void color(CALayer *layer, CGFloat red, CGFloat green, CGFloat blue) {
    CGColorRef value = CGColorCreateGenericRGB(red, green, blue, 1);
    layer.backgroundColor = value;
    CGColorRelease(value);
}

static CALayer *box(CGFloat x, CGFloat y, CGFloat width, CGFloat height) {
    CALayer *layer = [CALayer layer];
    layer.frame = CGRectMake(x, y, width, height);
    color(layer, between(0, 1), between(0, 1), between(0, 1));
    return layer;
}

static void fillSurface(IOSurfaceRef surface, uint32_t value) {
    IOSurfaceLock(surface, 0, NULL);
    for (int y = 0; y < 32; y++) {
        uint32_t *row = (uint32_t *) ((char *) IOSurfaceGetBaseAddress(surface) + y * IOSurfaceGetBytesPerRow(surface));
        for (int x = 0; x < 32; x++)
            row[x] = value;
    }
    IOSurfaceUnlock(surface, 0, NULL);
}

static void present(CAMetalLayer *layer, id<MTLCommandQueue> queue, double red) {
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(red, 0.5, 0.1, 1);
    id<MTLCommandBuffer> buffer = [queue commandBuffer];
    [[buffer renderCommandEncoderWithDescriptor: pass] endEncoding];
    [buffer presentDrawable: drawable];
    [buffer commit];
    [buffer waitUntilCompleted];
}

static BOOL onSurface(CAMetalLayer *layer) {
    SEL sel = NSSelectorFromString(@"presentsThroughSwapchain"); // Darling's own
    return [layer respondsToSelector: sel] && ((BOOL (*)(id, SEL)) objc_msgSend)(layer, sel);
}

// A frame with the Metal layer where it has to be after a change, then others with a new drawable and without one
static void placed(CAMetalLayer *metal, id<MTLCommandQueue> queue, CALayer *caret, BOOL surface, const char *what) {
    need(frame(what), what);
    if (onSurface(metal) != surface) {
        fprintf(stderr, "FAIL: %s: %s\n", what, surface ? "no surface of its own" : "still on its surface");
        failures++;
    }
    for (int i = 0; i < 3; i++) {
        present(metal, queue, (i % 3) / 2.0);
        run(0.03);
        color(caret, 1, i % 2, 0.5);
        frame(what);
    }
}

// Returns NO when the driver gives no layer a surface of its own.
static BOOL switchSurfaces(Class class, CALayer *tree, id<MTLDevice> device, id<MTLCommandQueue> queue) {
    CALayer *parent = box(66, 246, 60, 46), *cover = box(20, 10, 12, 12), *caret = box(140, 250, 2, 18);
    CAMetalLayer *metal = [class layer];
    metal.device = device;
    metal.drawableSize = CGSizeMake(40, 30);
    metal.frame = CGRectMake(4, 4, 40, 30);
    [parent addSublayer: metal];
    [tree addSublayer: parent];
    [tree addSublayer: caret];
    frame("a Metal layer that may have a surface");
    for (int i = 0; i < 20 && !onSurface(metal); i++) {
        present(metal, queue, 1);
        run(0.05);
    }
    BOOL surface = onSurface(metal);
    if (surface) {
        unsigned before = parts;
        color(parent, 0.9, 0.2, 0.9);
        placed(metal, queue, caret, YES, "a Metal layer on its surface");
        for (int i = 0; i < 2; i++) {
            [parent addSublayer: cover];
            placed(metal, queue, caret, NO, "a covered Metal layer");
            [cover removeFromSuperlayer];
            placed(metal, queue, caret, YES, "a Metal layer that is uncovered");
        }
        metal.cornerRadius = 8;
        metal.masksToBounds = YES;
        placed(metal, queue, caret, NO, "a Metal layer with round corners");
        metal.cornerRadius = 0;
        metal.masksToBounds = NO;
        placed(metal, queue, caret, YES, "a Metal layer without round corners");
        // Only the parent changes here.
        parent.cornerRadius = 12;
        parent.masksToBounds = YES;
        placed(metal, queue, caret, NO, "a Metal layer in round corners");
        parent.cornerRadius = 0;
        parent.masksToBounds = NO;
        placed(metal, queue, caret, YES, "a Metal layer out of round corners");
        parent.geometryFlipped = YES;
        placed(metal, queue, caret, YES, "a Metal layer in a flipped parent");
        [parent addSublayer: cover];
        placed(metal, queue, caret, NO, "a covered Metal layer in a flipped parent");
        [cover removeFromSuperlayer];
        placed(metal, queue, caret, YES, "an uncovered Metal layer in a flipped parent");
        need(parts - before > 30, "these frames are drawn in part");
    }
    [parent removeFromSuperlayer];
    [caret removeFromSuperlayer];
    frame("without the Metal layer and its parent");
    return surface;
}

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    int changes = argc > 1 ? atoi(argv[1]) : 150;
    if (argc > 2)
        state = atoi(argv[2]);
    if ([NSApplication sharedApplication] == nil || [NSScreen mainScreen] == nil)
        return 77;
    Class contextClass = NSClassFromString(@"CALayerContext");
    originalRender = method_setImplementation(class_getInstanceMethod(contextClass, NSSelectorFromString(@"renderLayerTree:")), (IMP) drewTree);
    originalPart = method_setImplementation(class_getInstanceMethod([CARenderer class], NSSelectorFromString(@"_renderPreparedRect:")), (IMP) drewPart);

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 440, 340) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    Colored *behind = [[Colored alloc] initWithFrame: NSMakeRect(0, 0, 440, 340)];
    [window setContentView: behind];
    NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(20, 20, 400, 300)];
    [view setWantsLayer: YES];
    [behind addSubview: view];
    [CATransaction begin];
    [CATransaction setDisableActions: YES];

    CALayer *tree = [view layer];
    CALayer *panel = box(10, 10, 180, 120);
    panel.shadowOpacity = 0.7;
    panel.shadowRadius = 6;
    CALayer *caret = box(20, 20, 2, 18);
    [panel addSublayer: caret];
    CALayer *group = box(210, 20, 150, 110);
    group.opacity = 0.7;
    group.cornerRadius = 12;
    group.masksToBounds = YES;
    [group addSublayer: box(-10, 30, 60, 40)];
    CALayer *clear = [CALayer layer]; // the view behind shows here
    clear.frame = CGRectMake(20, 180, 60, 60);
    clear.borderWidth = 2;
    CALayer *moving = box(100, 180, 24, 24);
    moving.transform = CATransform3DMakeRotation(0.4, 0, 0, 1);
    CALayer *stripes = box(230, 170, 30, 100);
    CABackdropLayer *glass = [CABackdropLayer layer];
    glass.frame = CGRectMake(210, 190, 90, 60);
    CAFilter *filter = [CAFilter filterWithType: kCAFilterGaussianBlur];
    [filter setValue: [NSNumber numberWithInt: 5] forKey: kCAFilterInputRadius];
    glass.backgroundFilters = [NSArray arrayWithObject: filter];
    CALayer *blurred = box(330, 200, 30, 30);
    CIFilter *blur = [CIFilter filterWithName: @"CIGaussianBlur"];
    [blur setValue: [NSNumber numberWithInt: 3] forKey: @"inputRadius"];
    if (blur != nil)
        blurred.filters = [NSArray arrayWithObject: blur];
    IOSurfaceRef surface = IOSurfaceCreate((CFDictionaryRef) [NSDictionary dictionaryWithObjectsAndKeys:
            [NSNumber numberWithInt: 32], (id) kIOSurfaceWidth, [NSNumber numberWithInt: 32], (id) kIOSurfaceHeight,
            [NSNumber numberWithInt: 4], (id) kIOSurfaceBytesPerElement, [NSNumber numberWithInt: 'BGRA'], (id) kIOSurfacePixelFormat, nil]);
    fillSurface(surface, 0xff2040c0);
    CALayer *surfaceLayer = box(120, 230, 32, 32);
    surfaceLayer.contents = (id) surface;
    CALayer *all[] = {panel, group, clear, moving, stripes, glass, blurred, surfaceLayer};
    for (size_t i = 0; i < sizeof(all) / sizeof(all[0]); i++)
        [tree addSublayer: all[i]];

    [window orderFront: nil];
    run(1.0);
    root = [[tree _context] layer];
    if ([tree _context] == nil)
        return 77;
    run(0.3);
    [tree setNeedsDisplay];
    for (int i = 0; i < 5; i++) {
        color(caret, i % 2, 0, 0);
        need(frame("settling"), "a change gets a frame");
    }

    parts = 0;
    color(caret, 0.5, 0.5, 1);
    need(frame("caret"), "the caret gets a frame");
    printf("a caret: %g of %g pixels\n", partArea, wholeArea);
    // A back buffer that is some frames old lacks what they changed too.
    for (int i = 0; i < 5; i++) {
        moving.position = CGPointMake(120 + i, 160);
        need(frame("small layer"), "a moved layer gets a frame");
    }
    need(parts > 0 && partArea > 0 && partArea < wholeArea / 10, "a small change draws a small part");

    CALayer *movable[] = {caret, moving, stripes, blurred, surfaceLayer, clear};
    for (int i = 0; i < changes; i++) {
        CALayer *layer = movable[below(6)];
        switch (below(6)) {
        case 0: case 1: layer.position = CGPointMake(layer.position.x + between(-8, 8), layer.position.y + between(-8, 8)); break;
        case 2: color(layer, between(0, 1), between(0, 1), between(0, 1)); break;
        case 3: layer.opacity = between(0, 1); break;
        case 4: layer.zPosition = below(3); break;
        case 5: layer.hidden = !layer.hidden; break;
        }
        frame("random change"); // there may be none for a value it already had
        if (below(3) == 0)
            run(0.03);
    }
    surfaceLayer.hidden = blurred.hidden = clear.hidden = caret.hidden = NO;
    surfaceLayer.opacity = blurred.opacity = clear.opacity = caret.opacity = 1;
    frame("shown again");
    unsigned partsOfChanges = parts;
    need(changes < 20 || parts > (unsigned) changes / 3, "most small changes are drawn in part");

    // Written to without a word to the layer: the next frame, for another reason, shows it.
    fillSurface(surface, 0xffc02040);
    color(caret, 0, 1, 0);
    frame("surface pixels");
    if (blur != nil) {
        [blur setValue: [NSNumber numberWithInt: 7] forKey: @"inputRadius"];
        color(caret, 0, 1, 1);
        frame("filter value");
    }
    [filter setValue: [NSNumber numberWithInt: 11] forKey: kCAFilterInputRadius];
    color(caret, 1, 1, 0);
    frame("backdrop radius");

    ClearingLayer *opengl = [ClearingLayer layer];
    opengl.frame = CGRectMake(20, 250, 40, 30);
    [tree addSublayer: opengl];
    for (int i = 0; i < 6; i++) {
        opengl->_green = (i % 3) / 2.0;
        if (i % 2 == 0)
            [opengl setNeedsDisplay];
        color(caret, i % 2, 1, 1);
        frame("an OpenGL layer");
    }

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    id<MTLCommandQueue> queue = [device newCommandQueue];
    if (queue != nil) {
        CAMetalLayer *metal = [CAMetalLayer layer];
        metal.device = device;
        metal.frame = CGRectMake(70, 250, 40, 30);
        metal.drawableSize = CGSizeMake(40, 30);
        [tree addSublayer: metal];
        frame("a Metal layer without a frame");
        for (int i = 0; i < 6; i++) {
            present(metal, queue, (i % 3) / 2.0);
            frame("a Metal layer");
            color(caret, i % 2, 1, 1);
            frame("a Metal layer with its last frame");
        }
        [metal removeFromSuperlayer];
        frame("without the Metal layer");

        // A surface of its own is above the window, so no layer may be at another depth.
        for (size_t i = 0; i < sizeof(all) / sizeof(all[0]); i++)
            all[i].zPosition = 0;
        frame("all layers at one depth");
        BOOL plain = switchSurfaces([CAMetalLayer class], tree, device, queue);
        BOOL derived = switchSurfaces([OwnMetalLayer class], tree, device, queue);
        need(plain == derived, "a subclass of CAMetalLayer gets a surface like the class itself");
        printf("Metal layers on surfaces of their own: %s\n", plain ? "yes" : "no, the driver has none here");
    }

    for (int i = 0; i < 4; i++) {
        behind->_red = i % 2;
        [behind setNeedsDisplayInRect: NSMakeRect(0, 0, 440, 340)];
        [behind displayIfNeeded];
        color(caret, i % 2, 1, 0);
        frame("pixels behind");
        run(0.05);
    }

    CABasicAnimation *late = [CABasicAnimation animationWithKeyPath: @"position.x"];
    late.byValue = [NSNumber numberWithInt: 40];
    late.beginTime = CACurrentMediaTime() + 0.2;
    appears = late.beginTime;
    late.duration = 1e-6;
    late.fillMode = kCAFillModeForwards;
    late.removedOnCompletion = NO;
    [moving addAnimation: late forKey: @"late"];
    doing = "late animation";
    run(0.5);
    color(caret, 0, 0, 1);
    frame("after the late animation");
    [moving removeAllAnimations];
    frame("without the late animation");

    for (int i = 0; i < 6; i++) {
        [view setFrame: NSMakeRect(20, 20, 400 - 25 * (i % 3), 300 - 15 * (i % 4))];
        frame("resized view");
        color(caret, i % 2, 0, 0.5);
        frame("after the resize");
        color(caret, i % 2, 0, 0.7);
        frame("after the resize, second");
    }
    [view setFrameOrigin: NSMakePoint(35, 10)];
    color(caret, 0.1, 0, 0.7);
    frame("moved view");
    [view setHidden: YES];
    color(caret, 0.2, 0.3, 0.7);
    moving.position = CGPointMake(60, 60);
    run(0.2);
    [view setHidden: NO];
    frame("shown view");
    color(caret, 0.7, 0.3, 0.2);
    frame("after it was shown");
    [window orderOut: nil];
    moving.position = CGPointMake(160, 60);
    run(0.2);
    [window orderFront: nil];
    doing = "window shown again";
    run(0.3);
    color(caret, 0.7, 0.9, 0.2);
    frame("after the window was shown");
    // What a window system does that loses the pixels of a covered window
    parts = 0;
    [[NSNotificationCenter defaultCenter] postNotificationName: @"CGSubWindowContentsWereLost" object: [[tree _context] subwindow]];
    need(frame("lost pixels"), "a frame follows when pixels were lost");
    need(parts == 0, "that frame is whole");

    printf("%u frames compared, %u of %d changes drawn in part, %s Metal layer, %d failures\n", compared, partsOfChanges, changes,
           queue != nil ? "with a" : "no", failures);
    [CATransaction commit];
    root = nil;
    [window close];
    [pool drain];
    return failures != 0;
}
