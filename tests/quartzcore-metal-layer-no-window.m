// A CAMetalLayer that is in no window has drawables too. The frames presented to it are reported as dropped, and the last one
// shows when the layer gets a window. macOS 26.7.3 passes this test.
//
// Needs a display (Xvfb is enough) and a Metal device (any Vulkan driver, e.g. lavapipe). Prints SKIP and exits 0 without a
// device. Build against AppKit, Metal and QuartzCore.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdatomic.h>
#include <stdio.h>

enum { kSize = 64, kFrames = 12 };

static int failures;
static id<MTLCommandQueue> queue;

static void expect(BOOL condition, const char *what) {
    printf("%s: %s\n", condition ? "PASS" : "FAIL", what);
    failures += !condition;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static CAMetalLayer *makeLayer(void) {
    CAMetalLayer *layer = [CAMetalLayer layer];
    layer.device = queue.device;
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    layer.frame = CGRectMake(0, 0, kSize, kSize);
    layer.drawableSize = CGSizeMake(kSize, kSize);
    return layer;
}

static BOOL renderFrame(CAMetalLayer *layer, double red, double green, MTLDrawablePresentedHandler handler) {
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (drawable == nil)
        return NO;
    if (handler != nil)
        [drawable addPresentedHandler: handler];
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(red, green, 0, 1);
    id<MTLCommandBuffer> commands = [queue commandBuffer];
    [[commands renderCommandEncoderWithDescriptor: pass] endEncoding];
    [commands presentDrawable: drawable];
    [commands commit];
    return YES;
}

static void renderFrames(const char *where) {
    static atomic_int dropped, shown;
    CAMetalLayer *layer = makeLayer();
    int drawables = 0;
    char what[100];

    dropped = shown = 0;
    CFTimeInterval begin = CACurrentMediaTime();
    for (int i = 0; i < kFrames; i++) {
        @autoreleasepool {
            drawables += renderFrame(layer, 1, 0, ^(id<MTLDrawable> drawable) {
                atomic_fetch_add(drawable.presentedTime > 0 ? &shown : &dropped, 1);
            });
        }
        if (drawables <= i)
            break;
    }
    printf("INFO %s: %d frames in %.0f ms\n", where, drawables, (CACurrentMediaTime() - begin) * 1000);
    snprintf(what, sizeof(what), "%s: a drawable for every frame", where);
    expect(drawables == kFrames, what);

    [NSThread sleepForTimeInterval: 0.5];
    printf("INFO %s: %d dropped, %d shown\n", where, dropped, shown);
    snprintf(what, sizeof(what), "%s: the frames are reported as dropped", where);
    expect(dropped == kFrames && shown == 0, what);
}

static atomic_int deallocated;

@interface Canary : NSObject
@end

@implementation Canary
- (void) dealloc {
    atomic_fetch_add(&deallocated, 1);
    [super dealloc];
}
@end

static void releaseLayer(void) {
    @autoreleasepool {
        CAMetalLayer *layer = makeLayer();
        Canary *canary = [Canary new];
        objc_setAssociatedObject(layer, &deallocated, canary, OBJC_ASSOCIATION_RETAIN);
        [canary release];
        renderFrame(layer, 1, 0, nil);
        renderFrame(layer, 1, 0, nil);
    }
    spin(1);
    expect(deallocated == 1, "a layer with presented frames goes away");
}

static NSWindow *showInWindow(CAMetalLayer *layer, BOOL inSubview) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, kSize, kSize)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    window.releasedWhenClosed = NO;
    window.backgroundColor = [NSColor blueColor];
    NSView *view = [window contentView];
    if (inSubview) {
        [view setWantsLayer: YES];
        view = [[[NSView alloc] initWithFrame: [view bounds]] autorelease];
    }
    [view setLayer: layer];
    [view setWantsLayer: YES];
    if (inSubview)
        [[window contentView] addSubview: view];
    [window orderFrontRegardless];
    return window;
}

static void expectColor(NSWindow *window, int red, int green, const char *what) {
    // the SDK of macOS 15 and later does not declare it any more
    CGImageRef (*capture)(CGRect, uint32_t, uint32_t, uint32_t) = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef image = capture(CGRectNull, 1 << 3 /* this window */, (uint32_t) window.windowNumber, 1 /* no shadow */);
    uint8_t pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
    if (image != NULL)
        CGContextDrawImage(context, CGRectMake(-kSize / 2, -kSize / 2, kSize, kSize), image);
    printf("INFO %s: %d,%d,%d\n", what, pixel[0], pixel[1], pixel[2]);
    expect(abs(pixel[0] - red) < 30 && abs(pixel[1] - green) < 30 && pixel[2] < 30, what);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    CGImageRelease(image);
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (device == nil) {
            puts("SKIP: no Metal device");
            return 0;
        }
        queue = [device newCommandQueue];
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        [NSApp finishLaunching];

        renderFrames("main thread");
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [NSThread detachNewThreadWithBlock: ^{
            @autoreleasepool {
                renderFrames("another thread");
            }
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);

        releaseLayer();
        for (int inSubview = 0; inSubview < 2; inSubview++) {
            printf("INFO %s\n", inSubview ? "layer of a subview" : "layer of the content view");
            CAMetalLayer *layer = makeLayer();
            expect(renderFrame(layer, 0, 1, nil) && renderFrame(layer, 1, 0, nil), "two frames before the window");
            spin(0.3);
            NSWindow *window = showInWindow(layer, inSubview);
            spin(1);
            expectColor(window, 255, 0, "the window shows the last of them");
            expect(renderFrame(layer, 0, 1, nil), "a frame in the window");
            spin(0.5);
            expectColor(window, 0, 255, "the window shows it");
            spin(0.5);
            expectColor(window, 0, 255, "and keeps it");
            [window close];
        }
    }
    puts(failures ? "FAILED" : "PASSED");
    return failures != 0;
}
