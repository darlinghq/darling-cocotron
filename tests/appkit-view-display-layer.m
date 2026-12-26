// Copyright (C) 2026 Lubos Dolezel
//
// A layer-backed view is its layer's delegate. When its class implements the CALayerDelegate method -displayLayer:,
// AppKit displays the view through it instead of -drawRect:. For the backing layer AppKit makes, -updateLayer still
// comes first when -wantsUpdateLayer is YES. For a layer from an overridden -makeBackingLayer (here a CAMetalLayer),
// redisplaying the view displays the layer only when the layer contents redraw policy is not Never (the default for
// such a layer); then -displayLayer: is called whatever -wantsUpdateLayer says. -setNeedsDisplay on that layer gets
// -displayLayer: called too, but presenting a drawable into it does not. A -displayLayer: that renders more frames
// than the layer has drawables gets a drawable for each of them.
// Passes on macOS 27.3 (arm64) as on Darling.
// Build: clang -framework AppKit -framework QuartzCore -framework Metal appkit-view-display-layer.m
#import <AppKit/AppKit.h>
#import <QuartzCore/CAMetalLayer.h>
#import <Metal/Metal.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, label) do { if (!(cond)) { printf("FAIL %s (line %d)\n", label, __LINE__); failures++; } } while (0)

static int displayLayerCalls, drawRectCalls, updateLayerCalls;
static BOOL metalLayer, updatesLayer, resizePolicy;
// frames the view renders into its CAMetalLayer in each -displayLayer:, and how many drawables it got
static int framesPerDisplay, framesRendered, framesWithoutDrawable;
static id<MTLCommandQueue> queue;

static void renderFrame(CAMetalLayer *layer) {
    @autoreleasepool {
        id<CAMetalDrawable> drawable = [layer nextDrawable];
        if (drawable == nil) {
            framesWithoutDrawable++;
            return;
        }
        MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture = drawable.texture;
        pass.colorAttachments[0].loadAction = MTLLoadActionClear;
        pass.colorAttachments[0].storeAction = MTLStoreActionStore;
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0.5, 1, 1);
        id<MTLCommandBuffer> buffer = [queue commandBuffer];
        [[buffer renderCommandEncoderWithDescriptor: pass] endEncoding];
        [buffer presentDrawable: drawable];
        [buffer commit];
        framesRendered++;
    }
}

@interface DisplayLayerView : NSView
@end

@implementation DisplayLayerView
- (CALayer *) makeBackingLayer {
    return metalLayer ? [CAMetalLayer layer] : [super makeBackingLayer];
}
- (void) displayLayer: (CALayer *) layer {
    displayLayerCalls++;
    for (int i = 0; i < framesPerDisplay; i++)
        renderFrame((CAMetalLayer *) layer);
}
- (void) drawRect: (NSRect) rect { drawRectCalls++; }
- (BOOL) wantsUpdateLayer { return updatesLayer; }
- (void) updateLayer { updateLayerCalls++; }
- (NSViewLayerContentsRedrawPolicy) layerContentsRedrawPolicy {
    return resizePolicy ? NSViewLayerContentsRedrawDuringViewResize : [super layerContentsRedrawPolicy];
}
@end

static void spin(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static void reset(void) {
    displayLayerCalls = drawRectCalls = updateLayerCalls = 0;
}

static NSWindow *showView(DisplayLayerView **view) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 150)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    *view = [[DisplayLayerView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)];
    [*view setWantsLayer: YES];
    [window setContentView: *view];
    [window orderFront: nil];
    spin(1.0);
    return window;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
        DisplayLayerView *view;
        NSWindow *window;

        CHECK(![NSView instancesRespondToSelector: @selector(displayLayer:)], "NSView itself has no -displayLayer:");

        // AppKit's backing layer, no -wantsUpdateLayer
        metalLayer = NO; updatesLayer = NO; resizePolicy = NO;
        reset();
        window = showView(&view);
        CHECK(displayLayerCalls > 0, "backing layer: shown through -displayLayer:");
        CHECK(drawRectCalls == 0, "backing layer: -drawRect: not called");
        reset();
        [view setNeedsDisplay: YES];
        spin(0.5);
        CHECK(displayLayerCalls > 0 && drawRectCalls == 0, "backing layer: redisplayed through -displayLayer:");
        [window orderOut: nil];

        // AppKit's backing layer, -wantsUpdateLayer YES: -updateLayer comes first
        updatesLayer = YES;
        reset();
        window = showView(&view);
        reset();
        [view setNeedsDisplay: YES];
        spin(0.5);
        CHECK(updateLayerCalls > 0, "wantsUpdateLayer: -updateLayer called");
        CHECK(displayLayerCalls == 0 && drawRectCalls == 0, "wantsUpdateLayer: neither -displayLayer: nor -drawRect:");
        [window orderOut: nil];

        // a CAMetalLayer of the view's own, default (Never) redraw policy
        metalLayer = YES; updatesLayer = NO;
        reset();
        window = showView(&view);
        CHECK([[view layer] isKindOfClass: [CAMetalLayer class]], "metal: the view's own layer");
        CHECK([view layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever, "metal: Never by default");
        reset();
        [view setNeedsDisplay: YES];
        spin(0.5);
        CHECK(displayLayerCalls == 0 && drawRectCalls == 0 && updateLayerCalls == 0, "metal, Never: view not redisplayed");
        reset();
        [[view layer] setNeedsDisplay];
        spin(0.5);
        CHECK(displayLayerCalls > 0, "metal: layer -setNeedsDisplay calls -displayLayer:");
        CHECK(drawRectCalls == 0 && updateLayerCalls == 0, "metal: layer -setNeedsDisplay draws nothing else");

        // presenting into the layer does not ask the delegate to display it
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device != nil) {
            CAMetalLayer *layer = (CAMetalLayer *) [view layer];
            layer.device = device;
            layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
            layer.drawableSize = CGSizeMake(200, 150);
            queue = [device newCommandQueue];
            reset();
            for (int i = 0; i < 3; i++) {
                renderFrame(layer);
                spin(0.2);
            }
            CHECK(framesRendered == 3, "metal: a drawable for each frame");
            CHECK(displayLayerCalls == 0, "metal: presenting does not call -displayLayer:");

            // More frames in one -displayLayer: than the layer has drawables: each still gets one, without
            // waiting out the one-second -nextDrawable timeout.
            framesPerDisplay = (int) layer.maximumDrawableCount + 2;
            framesRendered = framesWithoutDrawable = 0;
            NSDate *start = [NSDate date];
            for (int i = 0; i < 2; i++) {
                [layer setNeedsDisplay];
                spin(0.3);
            }
            NSTimeInterval took = -[start timeIntervalSinceNow];
            framesPerDisplay = 0;
            CHECK(framesWithoutDrawable == 0, "metal: no frame in -displayLayer: without a drawable");
            CHECK(framesRendered == 2 * ((int) layer.maximumDrawableCount + 2), "metal: every frame rendered");
            CHECK(took < 1.5, "metal: frames in -displayLayer: do not wait for drawables");
        } else {
            printf("no Metal device: present check skipped\n");
        }
        [window orderOut: nil];

        // the same with a redraw policy other than Never: -displayLayer:, even with -wantsUpdateLayer YES
        resizePolicy = YES;
        for (int wants = 0; wants < 2; wants++) {
            updatesLayer = wants;
            reset();
            window = showView(&view);
            reset();
            [view setNeedsDisplay: YES];
            spin(0.5);
            CHECK(displayLayerCalls > 0, "metal, DuringViewResize: redisplayed through -displayLayer:");
            CHECK(drawRectCalls == 0 && updateLayerCalls == 0, "metal, DuringViewResize: nothing else");
            [window orderOut: nil];
        }
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
