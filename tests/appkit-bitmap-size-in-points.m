// Copyright (C) 2026 Darling contributors
//
// A bitmap is drawn into in points of its size, whatever its number of pixels: its graphics context is scaled, and
// -cacheDisplayInRect:toBitmapImageRep: puts the lower left corner of the rectangle at that of the bitmap and leaves
// alone what the view does not paint. -bitmapImageRepForCachingDisplayInRect: makes a bitmap of the rectangle's size, also
// where that reaches outside the view. No window is shown. Passes on macOS 26.7.3.
// Build: clang -framework AppKit appkit-bitmap-size-in-points.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond, ...) do { if (cond) printf("PASS "); else { printf("FAIL "); ++failures; } printf(__VA_ARGS__); printf("\n"); } while (0)

// Black, with a white mark of 4 x 2 at the origin.
@interface MarkedView : NSView {
  @public
    BOOL flipped;
}
@end
@implementation MarkedView
- (BOOL) isFlipped {
    return flipped;
}
- (void) drawRect: (NSRect) rect {
    [[NSColor colorWithDeviceWhite: 0 alpha: 1] set];
    NSRectFill([self bounds]);
    [[NSColor colorWithDeviceWhite: 1 alpha: 1] set];
    NSRectFill(NSMakeRect(0, 0, 4, 2));
}
@end

// A bitmap with 0x80 in every byte.
static NSBitmapImageRep *makeBitmap(int width, int height, NSSize size) {
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: width pixelsHigh: height
            bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
            bytesPerRow: width * 4 bitsPerPixel: 32] autorelease];
    [rep setSize: size];
    memset([rep bitmapData], 0x80, width * 4 * height);
    return rep;
}

// The pixels with an alpha of 255, from the upper left corner; only the white ones if asked.
static NSRect painted(NSBitmapImageRep *rep, BOOL white) {
    NSRect result = NSZeroRect;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
        for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
            unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * 4;
            if (p[3] == 255 && (!white || p[0] > 200))
                result = NSUnionRect(result, NSMakeRect(x, y, 1, 1));
        }
    return result;
}

static void checkRect(const char *what, NSRect got, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    CHECK(NSEqualRects(got, NSMakeRect(x, y, w, h)), "%s: %s, expected %g %g %g %g", what,
          [NSStringFromRect(got) UTF8String], x, y, w, h);
}

static void checkContext(int width, int height, NSSize size, CGFloat w, CGFloat h) {
    NSBitmapImageRep *rep = makeBitmap(width, height, size);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [[NSColor colorWithDeviceWhite: 1 alpha: 1] set];
    NSRectFill(NSMakeRect(0, 0, 4, 2));
    [[NSGraphicsContext currentContext] flushGraphics];
    [NSGraphicsContext restoreGraphicsState];
    char what[80];
    snprintf(what, sizeof what, "4 x 2 in %d x %d pixels of size %g x %g", width, height, size.width, size.height);
    checkRect(what, painted(rep, NO), 0, height - h, w, h);
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    checkContext(20, 10, NSMakeSize(20, 10), 4, 2);
    checkContext(40, 20, NSMakeSize(20, 10), 8, 4);
    checkContext(20, 10, NSMakeSize(40, 20), 2, 1);
    checkContext(40, 10, NSMakeSize(20, 10), 8, 2);

    NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(10.5, 10.5)] autorelease];
    [image lockFocus];
    CGAffineTransform t = CGContextGetCTM((CGContextRef) [[NSGraphicsContext currentContext] graphicsPort]);
    CHECK(t.a == 1 && t.d == 1, "lockFocus on an image of 10.5 points: scale %g %g", t.a, t.d);
    [image unlockFocus];
    CHECK(NSEqualSizes([image size], NSMakeSize(10.5, 10.5)), "the image keeps its size");

    MarkedView *view = [[[MarkedView alloc] initWithFrame: NSMakeRect(3, 3, 20, 10)] autorelease];
    for (int flipped = 0; flipped < 2; flipped++) {
        view->flipped = flipped;
        printf("%s view of 20 x 10\n", flipped ? "flipped" : "unflipped");

        // the whole view fills a bitmap of its size, at any number of pixels
        NSBitmapImageRep *rep = makeBitmap(40, 20, NSMakeSize(20, 10));
        [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
        checkRect("view, 2 pixels a point", painted(rep, NO), 0, 0, 40, 20);
        checkRect("mark, 2 pixels a point", painted(rep, YES), 0, flipped ? 0 : 16, 8, 4);

        // a larger bitmap: at its lower left corner, the rest unchanged
        rep = makeBitmap(30, 30, NSMakeSize(30, 30));
        [view cacheDisplayInRect: [view bounds] toBitmapImageRep: rep];
        checkRect("view in a larger bitmap", painted(rep, NO), 0, 20, 20, 10);
        checkRect("mark in a larger bitmap", painted(rep, YES), 0, flipped ? 20 : 28, 4, 2);
        CHECK([rep bitmapData][3] == 0x80, "the rest of it is unchanged");
        [view cacheDisplayInRect: NSMakeRect(2, 1, 10, 5) toBitmapImageRep: rep = makeBitmap(30, 30, NSMakeSize(30, 30))];
        checkRect("part of the view", painted(rep, NO), 0, 25, 10, 5);
        checkRect("mark in it", painted(rep, YES), 0, flipped ? 25 : 29, 2, 1);

        // a rectangle that reaches outside the view keeps its place
        NSRect around = NSMakeRect(-5, -5, 30, 20);
        [view cacheDisplayInRect: around toBitmapImageRep: rep = makeBitmap(30, 20, around.size)];
        checkRect("view in a rectangle around it", painted(rep, NO), 5, 5, 20, 10);

        // the bitmap that the view makes
        CGFloat scale = [[view bitmapImageRepForCachingDisplayInRect: [view bounds]] pixelsWide] / 20.0;
        rep = [view bitmapImageRepForCachingDisplayInRect: around];
        CHECK([rep pixelsWide] == 30 * scale && [rep pixelsHigh] == 20 * scale && NSEqualSizes([rep size], around.size),
              "bitmap for that rectangle: %d x %d, size %g x %g, scale %g", (int) [rep pixelsWide], (int) [rep pixelsHigh],
              [rep size].width, [rep size].height, scale);
        [view cacheDisplayInRect: around toBitmapImageRep: rep];
        checkRect("view in it", painted(rep, NO), 5 * scale, 5 * scale, 20 * scale, 10 * scale);
        CHECK([view bitmapImageRepForCachingDisplayInRect: NSMakeRect(50, 50, 5, 5)] != nil, "one for a rectangle outside the view");
        CHECK([view bitmapImageRepForCachingDisplayInRect: NSMakeRect(0, 0, 0, 5)] == nil, "none for an empty rectangle");
    }

    // in a window, the bitmap has the window's scale and still the rectangle's size
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 50) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: YES];
    [[window contentView] addSubview: view];
    CGFloat scale = [window backingScaleFactor];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: [view bounds]];
    CHECK([rep pixelsWide] == 20 * scale && NSEqualSizes([rep size], NSMakeSize(20, 10)),
          "in a window of scale %g: %d pixels wide, size %g x %g", scale, (int) [rep pixelsWide], [rep size].width, [rep size].height);

    printf(failures ? "RESULT %d failure(s)\n" : "PASS: appkit-bitmap-size-in-points\n", failures);
    [pool release];
    return failures != 0;
}
