// Copyright (C) 2026 Lubos Dolezel
//
// A graphics context for a bitmap starts like any other: it composites source over and smooths
// edges. Code that fills "with the current operation", as Swift's NSRect.fill() does, draws
// nothing if the operation starts as clear. An image with a drawing handler is drawn through such a context.
// Passes on macOS 26.7.3. Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static NSBitmapImageRep *bitmap(void) {
    return [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 8 pixelsHigh: 8 bitsPerSample: 8
            samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0
            bitsPerPixel: 0] autorelease];
}

static BOOL isRed(NSBitmapImageRep *rep) {
    NSColor *color = [[rep colorAtX: 4 y: 4] colorUsingColorSpace: [NSColorSpace deviceRGBColorSpace]];
    return color != nil && [color alphaComponent] > 0.9 && [color redComponent] > 0.9 && [color greenComponent] < 0.2;
}

static void fillWithCurrentOperation(NSRect rect) {
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] setFill];
    NSRectFillUsingOperation(rect, [[NSGraphicsContext currentContext] compositingOperation]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSBitmapImageRep *rep = bitmap();
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
        expect([context compositingOperation] == NSCompositingOperationSourceOver, "the operation is source over");
        expect([context shouldAntialias], "edges are smoothed");

        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];
        fillWithCurrentOperation(NSMakeRect(0, 0, 8, 8));
        [context flushGraphics];
        [NSGraphicsContext restoreGraphicsState];
        expect(isRed(rep), "a fill with the current operation is drawn");

        NSImage *image = [NSImage imageWithSize: NSMakeSize(8, 8) flipped: NO drawingHandler: ^BOOL(NSRect rect) {
            fillWithCurrentOperation(rect);
            return YES;
        }];
        NSRect rect = NSMakeRect(0, 0, 8, 8);
        CGImageRef drawn = [image CGImageForProposedRect: &rect context: nil hints: nil];
        expect(drawn != NULL && isRed([[[NSBitmapImageRep alloc] initWithCGImage: drawn] autorelease]),
               "an image with a drawing handler is drawn");
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures != 0;
}
