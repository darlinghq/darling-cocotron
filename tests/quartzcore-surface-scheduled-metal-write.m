// Copyright (C) 2027 Lubos Dolezel
// A surface that a layer shows may be written by Metal work that is scheduled and not complete yet: what Core Animation
// shows then is the result of that work, as for OpenGL (Apple's documentation of mixing Metal and OpenGL asks for
// -waitUntilScheduled only), and nothing else changes the layer afterwards. The surface was shown before, so that the
// renderer knows it. The work here clears the surface after enough other work to still run when the layer is
// drawn. Passes on macOS 27.3.
//
// Needs a display and a Metal device. Skipped where a window drawn by the GPU cannot be captured (Wayland).
#import <AppKit/AppKit.h>
#import <IOSurface/IOSurface.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

enum { kSize = 256 };

static void clear(id<MTLCommandBuffer> buffer, id<MTLTexture> texture, MTLClearColor color) {
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = color;
    [[buffer renderCommandEncoderWithDescriptor: pass] endEncoding];
}

typedef uint32_t CAContextID;

extern CAContextID CGSMainConnectionID(void);

@interface CAContext : NSObject
+ (instancetype) contextWithCGSConnection: (CAContextID) connection options: (NSDictionary *) options;
@property(readonly) CAContextID contextId;
@property(retain) CALayer *layer;
@end

@interface CALayerHost : CALayer
@property CAContextID contextId;
@end

static BOOL captured;

static BOOL shows(NSWindow *window, MTLClearColor wanted) {
    for (int i = 0; i < 20; i++) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
            CGImageRef image = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow,
                                                       (CGWindowID) window.windowNumber, kCGWindowImageBoundsIgnoreFraming);
            if (image == NULL)
                continue;
            captured = YES;
            NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
            CGImageRelease(image);
            NSColor *color = [[bitmap colorAtX: bitmap.pixelsWide / 2 y: bitmap.pixelsHigh / 2]
                    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (fabs(color.redComponent - wanted.red) < 0.5 && fabs(color.greenComponent - wanted.green) < 0.5 &&
                fabs(color.blueComponent - wanted.blue) < 0.5)
                return YES;
        }
    }
    return NO;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            printf("SKIP: no Metal device\n");
            return 77;
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        // A program draws into one while the other is shown.
        IOSurfaceRef surfaces[2];
        for (int i = 0; i < 2; i++)
            surfaces[i] = IOSurfaceCreate((CFDictionaryRef) @{
                (id) kIOSurfaceWidth: @(kSize),
                (id) kIOSurfaceHeight: @(kSize),
                (id) kIOSurfaceBytesPerElement: @4,
                (id) kIOSurfaceBytesPerRow: @(kSize * 4),
                (id) kIOSurfacePixelFormat: @((uint32_t) 'BGRA')
            });
        MTLTextureDescriptor *descriptor = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat: MTLPixelFormatBGRA8Unorm
                                                                                              width: kSize
                                                                                             height: kSize
                                                                                          mipmapped: NO];
        descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
        id<MTLTexture> textures[2];
        for (int i = 0; i < 2; i++)
            textures[i] = [device newTextureWithDescriptor: descriptor iosurface: surfaces[i] plane: 0];
        descriptor.width = descriptor.height = 4096;
        descriptor.storageMode = MTLStorageModePrivate;
        id<MTLTexture> large = [device newTextureWithDescriptor: descriptor];
        id<MTLCommandQueue> queue = [device newCommandQueue];
        if (textures[0] == nil || textures[1] == nil || large == nil) {
            printf("SKIP: no textures\n");
            return 77;
        }

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, kSize, kSize)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *view = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, kSize, kSize)] autorelease];
        view.wantsLayer = YES;
        window.contentView = view;
        CALayer *layer = [CALayer layer];
        layer.anchorPoint = CGPointZero;
        layer.bounds = CGRectMake(0, 0, kSize, kSize);
        [view.layer addSublayer: layer];
        [window orderFrontRegardless];

        int failures = 0;
        // As many passes as take about 0.4 s here
        int passes = 32;
        for (CFTimeInterval took = 0; took < 0.4 && passes < 65536; ) {
            passes *= 2;
            id<MTLCommandBuffer> buffer = [queue commandBuffer];
            for (int j = 0; j < passes; j++)
                clear(buffer, large, MTLClearColorMake((double) j / passes, 0, 0, 1));
            const CFTimeInterval start = CACurrentMediaTime();
            [buffer commit];
            [buffer waitUntilCompleted];
            took = CACurrentMediaTime() - start;
        }

        const MTLClearColor colors[] = {{1, 0, 0, 1}, {0, 1, 0, 1}, {0, 0, 1, 1}};
        CAContext *context = nil;
        // First with the layer in the window, then in a context that a host layer in the window shows. The context's tree
        // is drawn by the commit itself, as no run loop runs then.
        for (int remote = 0; remote < 2; remote++) {
            if (remote) {
                [CATransaction begin];
                [CATransaction setDisableActions: YES];
                [layer removeFromSuperlayer];
                context = [[CAContext contextWithCGSConnection: CGSMainConnectionID() options: @{}] retain];
                context.layer = layer;
                CALayerHost *host = [CALayerHost layer];
                host.anchorPoint = CGPointZero;
                host.contextId = context.contextId;
                [view.layer addSublayer: host];
                [CATransaction commit];
            }
            for (int i = 0; i < 8; i++) {
                MTLClearColor color = colors[i % 3];
                id<MTLCommandBuffer> buffer = [queue commandBuffer];
                for (int j = 0; i > 0 && j < passes; j++)
                    clear(buffer, large, MTLClearColorMake((double) j / passes, 0, 0, 1));
                // Every second frame is in the surface of the frame before it.
                int next = i / 2 % 2;
                clear(buffer, textures[next], color);
                [buffer commit];
                [buffer waitUntilScheduled];
                [CATransaction begin];
                [CATransaction setDisableActions: YES];
                layer.contents = (id) surfaces[!next];
                layer.contents = (id) surfaces[next];
                [CATransaction commit];
                const BOOL shown = shows(window, color);
                if (!captured) {
                    printf("SKIP: the window cannot be captured\n");
                    return 77;
                }
                if (!shown) {
                    printf("FAIL: frame %d is not shown%s\n", i, remote ? " by the host layer" : "");
                    failures++;
                }
            }
        }
        if (failures == 0)
            printf("PASS\n");
        return failures != 0;
    }
}
