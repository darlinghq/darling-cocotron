// Copyright (C) 2026 Lubos Dolezel
//
// A window whose content view is an OpenGL view still shows what is not part of that view: a change of the menu that is
// drawn in the window reaches the screen. The colors are read from the screen (CGWindowListCreateImage); where that
// cannot be read, or the window has no menu of its own, the test is skipped.
// Build without ARC.
#import <AppKit/AppKit.h>
#import <OpenGL/gl.h>
#include <stdio.h>

static void pump(NSOpenGLView *view, NSTimeInterval seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        [[view openGLContext] makeCurrentContext];
        glClearColor(0, 1, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        [[view openGLContext] flushBuffer];
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny
                                            untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                               inMode: NSDefaultRunLoopMode
                                              dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

// The rightmost column of the strip above the content, in points, with something dark in it (the last menu title),
// or -1 when the strip cannot be read
static CGFloat lastTitleEnd(NSWindow *window) {
    CGImageRef image = CGWindowListCreateImage(CGRectNull, kCGWindowListOptionIncludingWindow,
            (CGWindowID) [window windowNumber], kCGWindowImageBoundsIgnoreFraming);
    if (image == NULL)
        return -1;
    NSBitmapImageRep *bitmap = [[[NSBitmapImageRep alloc] initWithCGImage: image] autorelease];
    CGImageRelease(image);
    CGFloat scale = [bitmap pixelsWide] / NSWidth([window frame]);
    NSInteger strip = (NSHeight([window frame]) - NSMaxY([[window contentView] frame])) * scale;
    NSInteger end = -1, light = 0;
    for (NSInteger x = 0; x < [bitmap pixelsWide]; x++) {
        for (NSInteger y = 2; y < strip - 2; y++) {
            NSColor *color = [bitmap colorAtX: x y: y];
            CGFloat brightness = ([color redComponent] + [color greenComponent] + [color blueComponent]) / 3;
            light += brightness > 0.8;
            if (brightness < 0.5)
                end = x;
        }
    }
    // A strip that is mostly not light was not read from a menu
    return light > [bitmap pixelsWide] * (strip - 4) / 2 ? end / scale : -1;
}

static void addMenu(NSMenu *menu, NSString *title) {
    NSMenuItem *item = [menu addItemWithTitle: title action: NULL keyEquivalent: @""];
    [item setSubmenu: [[[NSMenu alloc] initWithTitle: title] autorelease]];
}

int main(void) {
    [NSAutoreleasePool new];
    setvbuf(stdout, NULL, _IONBF, 0);
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy: NSApplicationActivationPolicyRegular];

    NSMenu *menu = [[NSMenu alloc] initWithTitle: @""];
    addMenu(menu, @"Test");
    [NSApp setMainMenu: menu];
    [NSApp finishLaunching];

    NSRect content = NSMakeRect(100, 100, 500, 200);
    NSWindow *window = [[NSWindow alloc] initWithContentRect: content
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSOpenGLView *view = [[NSOpenGLView alloc] initWithFrame: content pixelFormat: [NSOpenGLView defaultPixelFormat]];
    [window setContentView: view];
    [window makeKeyAndOrderFront: nil];
    [NSApp activateIgnoringOtherApps: YES];
    pump(view, 1);

    CGFloat before = lastTitleEnd(window);
    if (NSMaxY([[window contentView] frame]) >= NSHeight([window frame]) || before < 0) {
        printf("SKIP no menu in the window that can be read from the screen\n");
        return 77;
    }
    addMenu(menu, @"Another menu");
    pump(view, 1);
    CGFloat after = lastTitleEnd(window);
    BOOL shown = after > before + 20;
    printf("%s a menu that was added is shown (the titles end at %.0f, before at %.0f)\n", shown ? "PASS" : "FAIL", after, before);
    return !shown;
}
