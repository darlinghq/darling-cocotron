// Copyright (C) 2026 Lubos Dolezel
//
// An OpenGL surface that nothing was presented to covers nothing: a layer-hosting NSOpenGLView whose context is only
// made current shows its layer, a plain NSOpenGLView whose context never flushed takes no part of the window, and the
// surface shows once it is flushed (or, on X11, drawn into its front buffer), also when the flush comes from another
// thread and after a resize. Clicks on the surface reach the view. The colors are read from the screen (CGWindowListCreateImage). Where that cannot read it
// (Wayland), appkit-opengl-unpresented-surface-wayland.sh runs this with the argument "stages" and checks screenshots.
// Build without ARC.
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static void pump(NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

@interface Green : CAOpenGLLayer
@end
@implementation Green
- (void) drawInCGLContext: (CGLContextObj) context pixelFormat: (CGLPixelFormatObj) format
             forLayerTime: (CFTimeInterval) layerTime displayTime: (const CVTimeStamp *) displayTime {
    glClearColor(0, 1, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [super drawInCGLContext: context pixelFormat: format forLayerTime: layerTime displayTime: displayTime];
}
@end

@interface GLView : NSOpenGLView {
@public
    int clicks;
}
@end
@implementation GLView
- (void) drawRect: (NSRect) rect {
}
- (void) mouseDown: (NSEvent *) event {
    clicks++;
}
@end

// The color at the middle of the content of the window, as 'r', 'g', 'b' or '?' ('!' when it cannot be read)
static char colorOf(NSWindow *window) {
    CGImageRef image = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow,
            (CGWindowID) [window windowNumber], kCGWindowImageBoundsIgnoreFraming);
    if (image == NULL)
        return '!';
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    CGImageRelease(image);
    NSColor *color = [bitmap colorAtX: [bitmap pixelsWide] / 2 y: [bitmap pixelsHigh] / 2];
    CGFloat r = [color redComponent], g = [color greenComponent], b = [color blueComponent];
    return r > .8 && g < .2 && b < .2 ? 'r' : g > .8 && r < .2 && b < .2 ? 'g' : b > .8 && r < .2 && g < .2 ? 'b' : '?';
}

static BOOL stages;
static BOOL readable;

static void expectColor(NSWindow *window, char color, const char *what) {
    if (stages) {
        printf("STAGE %c %s\n", color, what);
        pump(3);
    } else if (readable) {
        expect(colorOf(window) == color, what);
    } else {
        printf("SKIP %s (the screen cannot be read)\n", what);
    }
}

static void fill(NSOpenGLContext *context, float r, float g, float b) {
    [context makeCurrentContext];
    glClearColor(r, g, b, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [context flushBuffer];
    [NSOpenGLContext clearCurrentContext];
}

static GLView *view(NSWindow **window, BOOL hosting) {
    *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                          styleMask: NSWindowStyleMaskTitled
                                            backing: NSBackingStoreBuffered
                                              defer: NO];
    [*window setBackgroundColor: [NSColor blueColor]];
    NSOpenGLPixelFormatAttribute attributes[] = {NSOpenGLPFADoubleBuffer, NSOpenGLPFAColorSize, 24, 0};
    NSOpenGLPixelFormat *format = [[NSOpenGLPixelFormat alloc] initWithAttributes: attributes];
    GLView *glView = [[GLView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200) pixelFormat: format];
    if (hosting) {
        Green *layer = [Green layer];
        [glView setLayer: layer];
        [glView setWantsLayer: YES];
    }
    [*window setContentView: glView];
    [*window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    pump(1);
    [[glView openGLContext] makeCurrentContext];
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT);
    [NSOpenGLContext clearCurrentContext];
    [[glView layer] setNeedsDisplay];
    pump(1);
    return glView;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];
        NSWindow *window;
        stages = argc > 1 && strcmp(argv[1], "stages") == 0;
        if (!stages) {
            window = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 200, 300, 200)
                                                 styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
            [window setBackgroundColor: [NSColor blueColor]];
            [window makeKeyAndOrderFront: nil];
            pump(1);
            readable = colorOf(window) == 'b';
            [window orderOut: nil];
        }

        view(&window, YES);
        expectColor(window, 'g', "the hosted layer shows under an unpresented surface");
        [window orderOut: nil];

        GLView *plain = view(&window, NO);
        expectColor(window, 'b', "an unpresented surface covers nothing");
        fill([plain openGLContext], 1, 0, 0);
        pump(1);
        expectColor(window, 'r', "the first flush shows the surface");

        [window setContentSize: NSMakeSize(360, 240)];
        pump(0.5);
        [[plain openGLContext] update];
        fill([plain openGLContext], 0, 1, 0);
        pump(1);
        expectColor(window, 'g', "and the next one after a resize");

        NSPoint point = [window convertBaseToScreen: NSMakePoint(180, 120)];
        CGPoint at = CGPointMake(point.x, [[NSScreen mainScreen] frame].size.height - point.y);
        for (CGEventType type = kCGEventLeftMouseDown; type <= kCGEventLeftMouseUp; type++) {
            CGEventRef event = CGEventCreateMouseEvent(NULL, type, at, kCGMouseButtonLeft);
            CGEventPost(kCGHIDEventTap, event);
            CFRelease(event);
            pump(0.3);
        }
        expect(plain->clicks == 1, "a click on the surface reaches the view");
        [window orderOut: nil];

        // drawing into the front buffer of a double buffered context is seen without a swap. Not on Wayland, where
        // nothing but a swap brings a buffer to the compositor.
        for (int finish = 0; finish < 2 && !stages; finish++) {
            GLView *front = view(&window, NO);
            [[front openGLContext] makeCurrentContext];
            glDrawBuffer(GL_FRONT);
            glClearColor(1, 0, 0, 1);
            glClear(GL_COLOR_BUFFER_BIT);
            if (finish)
                glFinish();
            else
                glFlush();
            pump(1);
            expectColor(window, 'r', finish ? "front buffer drawing shows at glFinish" : "front buffer drawing shows at glFlush");
            [NSOpenGLContext clearCurrentContext];
            [window orderOut: nil];
        }

        GLView *threaded = view(&window, NO);
        NSOpenGLContext *context = [threaded openGLContext];
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(0, 0), ^{
            fill(context, 1, 0, 0);
            dispatch_semaphore_signal(done);
        });
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        pump(1);
        expectColor(window, 'r', "a first flush on another thread shows it too");

        printf("%s\n", failures ? "FAILED" : "PASS: appkit-opengl-unpresented-surface");
    }
    return failures != 0;
}
