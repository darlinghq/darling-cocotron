// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework QuartzCore
/*
 Copyright (C) 2026 Darling Developers

 Licensed under the MIT license, the same as the rest of this project.
*/
// On the X11 backend a Metal layer presents to a child window of the native window of its view. X places it from the
// top, AppKit from the bottom, so its position depends on the height of the view's window. A view that sets the drawable
// size while it is resized gives the Metal window its new frame before the view's window has the new height; the Metal
// window was then left too high by the difference (or too low, when the window shrank).
//
// Needs an X display (Xvfb is enough) and no Metal device: the test takes the part of the layer and asks for the window
// itself. Prints SKIP elsewhere. Build without ARC against AppKit and QuartzCore; the surface header is private to Darling.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CAMetalLayerSurface.h>
#include <dlfcn.h>
#include <stdio.h>

@interface NSDisplay : NSObject
+ (NSDisplay *) currentDisplay;
@end

@interface NSView (NativeWindow)
- (id) _layerContextSubWindow;
@end

@interface NSObject (NativeWindow)
- (void) setFrame: (CGRect) frame;
@end

static int failures;

typedef int (*GetGeometryFunction)(void *, unsigned long, unsigned long *, int *, int *, unsigned *, unsigned *,
                                   unsigned *, unsigned *);

static void expectAt(void *display, CANativeSurface surface, int x, int y, unsigned width, unsigned height, const char *what) {
    GetGeometryFunction getGeometry = dlsym(RTLD_DEFAULT, "XGetGeometry");
    unsigned long root = 0;
    int gotX = -1, gotY = -1;
    unsigned gotWidth = 0, gotHeight = 0, border = 0, depth = 0;
    if (getGeometry != NULL)
        getGeometry(display, surface.window, &root, &gotX, &gotY, &gotWidth, &gotHeight, &border, &depth);
    BOOL right = gotX == x && gotY == y && gotWidth == width && gotHeight == height;
    printf("%s: %s (at %d,%d size %ux%u)\n", right ? "PASS" : "FAIL", what, gotX, gotY, gotWidth, gotHeight);
    failures += !right;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        id display = [NSDisplay currentDisplay];
        if (![NSStringFromClass([display class]) hasPrefix: @"X11"]) {
            printf("SKIP: not the X11 backend\n");
            return 0;
        }
        void *xdisplay = [display performSelector: @selector(display)];

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 160)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [[window contentView] setWantsLayer: YES];
        [window orderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];

        id<CAMetalLayerSurfaceProvider> native = [[window contentView] _layerContextSubWindow];
        int scale = (int) [window backingScaleFactor];
        CAMetalLayer *whole = [CAMetalLayer layer], *part = [CAMetalLayer layer];
        CANativeSurface wholeSurface = {}, partSurface = {};
        if (![native createMetalSurface: &wholeSurface forLayer: whole frame: CGRectMake(0, 0, 200, 160)] ||
            ![native createMetalSurface: &partSurface forLayer: part frame: CGRectMake(10, 20, 50, 40)]) {
            printf("FAIL: no window for a Metal layer\n");
            return 1;
        }
        expectAt(xdisplay, wholeSurface, 0, 0, 200 * scale, 160 * scale, "a layer that fills the view");
        expectAt(xdisplay, partSurface, 10 * scale, 100 * scale, 50 * scale, 40 * scale, "a layer in a corner");

        // The layer first, the view's window after it
        [native updateMetalSurface: &wholeSurface forLayer: whole frame: CGRectMake(0, 0, 200, 220)];
        [(id) native setFrame: CGRectMake(0, 0, 200, 220)];
        expectAt(xdisplay, wholeSurface, 0, 0, 200 * scale, 220 * scale, "the layer grew before the window");
        expectAt(xdisplay, partSurface, 10 * scale, 160 * scale, 50 * scale, 40 * scale, "a layer that kept its frame");

        [native updateMetalSurface: &wholeSurface forLayer: whole frame: CGRectMake(0, 0, 200, 100)];
        [(id) native setFrame: CGRectMake(0, 0, 200, 100)];
        expectAt(xdisplay, wholeSurface, 0, 0, 200 * scale, 100 * scale, "the layer shrank before the window");

        // The window first
        [(id) native setFrame: CGRectMake(0, 0, 200, 180)];
        [native updateMetalSurface: &wholeSurface forLayer: whole frame: CGRectMake(0, 0, 200, 180)];
        expectAt(xdisplay, wholeSurface, 0, 0, 200 * scale, 180 * scale, "the window grew before the layer");

        [native destroyMetalSurface: wholeSurface];
        [native destroyMetalSurface: partSurface];
        [(id) native setFrame: CGRectMake(0, 0, 200, 160)];
        [window close];
    }
    printf(failures == 0 ? "PASSED\n" : "FAILED\n");
    return failures != 0;
}
