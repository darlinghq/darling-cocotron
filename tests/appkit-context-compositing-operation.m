// Copyright (C) 2027 Darling contributors
//
// -[NSGraphicsContext compositingOperation] is part of the graphics state: it comes back when the state is restored, also
// after an image was drawn with another operation, so a fill with the current operation (the default of NSRect.fill() in
// Swift) draws as before. It is the blend mode of the CGContext, also when CGContextSetBlendMode() set it; one that is
// not a Porter-Duff operation reads as source-over (QUIRK). Drawing an image leaves the blend mode alone.
// Passes on macOS 26.7.3 (arm64). Build without ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    printf("%s %s\n", condition ? "PASS" : "FAIL", what);
    if (!condition)
        failures++;
}

static uint8_t pixels[8 * 8 * 4];

static CGContextRef newPort(void) {
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef port = CGBitmapContextCreate(pixels, 8, 8, 8, 8 * 4, rgb, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    return port;
}

// Red under a fill of half transparent blue with the current operation: source-over keeps some red, copy does not.
static BOOL currentFillKeepsWhatIsBelow(NSGraphicsContext *context) {
    [[NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, 8, 8), NSCompositingOperationCopy);
    [[NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 0.5] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, 0, 8, 8), [context compositingOperation]);
    [context flushGraphics];
    return pixels[4 * (8 * 4 + 4)] > 60;
}

static BOOL multiplies(CGContextRef port) {
    CGContextSaveGState(port);
    CGContextSetBlendMode(port, kCGBlendModeCopy);
    CGContextSetRGBFillColor(port, 1, 0, 0, 1);
    CGContextFillRect(port, CGRectMake(0, 0, 8, 8));
    CGContextRestoreGState(port);
    CGContextSetRGBFillColor(port, 0, 0, 1, 1);
    CGContextFillRect(port, CGRectMake(0, 0, 8, 8));
    CGContextFlush(port);
    return pixels[4 * (8 * 4 + 4)] < 10 && pixels[4 * (8 * 4 + 4) + 2] < 10;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGContextRef port = newPort();
        NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithCGContext: port flipped: NO];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext: context];

        [context saveGraphicsState];
        [context setCompositingOperation: NSCompositingOperationCopy];
        expect([context compositingOperation] == NSCompositingOperationCopy, "an operation that was set is read");
        [context restoreGraphicsState];
        expect([context compositingOperation] == NSCompositingOperationSourceOver, "-restoreGraphicsState brings it back");
        expect(currentFillKeepsWhatIsBelow(context), "then a fill with the current operation is source-over");

        [NSGraphicsContext saveGraphicsState];
        [context setCompositingOperation: NSCompositingOperationCopy];
        [NSGraphicsContext restoreGraphicsState];
        expect([context compositingOperation] == NSCompositingOperationSourceOver, "+restoreGraphicsState brings it back");

        CGContextSaveGState(port);
        CGContextSetBlendMode(port, kCGBlendModeDestinationOver);
        expect([context compositingOperation] == NSCompositingOperationDestinationOver, "the blend mode of the CGContext is read");
        CGContextRestoreGState(port);
        expect([context compositingOperation] == NSCompositingOperationSourceOver, "also after CGContextRestoreGState()");

        int wrong = 0;
        [context saveGraphicsState];
        for (NSCompositingOperation op = NSCompositingOperationClear; op <= NSCompositingOperationLuminosity; op++) {
            BOOL porterDuff = op <= NSCompositingOperationPlusLighter && op != NSCompositingOperationHighlight;
            [context setCompositingOperation: op];
            if ([context compositingOperation] != (porterDuff ? op : NSCompositingOperationSourceOver)) {
                printf("     %d reads as %d\n", (int) op, (int) [context compositingOperation]);
                wrong++;
            }
        }
        [context restoreGraphicsState];
        expect(wrong == 0, "every operation reads as on macOS");

        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 2 pixelsHigh: 2
                bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
                bytesPerRow: 0 bitsPerPixel: 0] autorelease];
        NSImage *image = [[[NSImage alloc] initWithSize: NSMakeSize(2, 2)] autorelease];
        [image addRepresentation: rep];
        [image drawInRect: NSMakeRect(0, 0, 2, 2) fromRect: NSZeroRect operation: NSCompositingOperationCopy fraction: 1];
        expect(currentFillKeepsWhatIsBelow(context), "a fill with the current operation after an image was copied");

        CGContextSaveGState(port);
        CGContextSetBlendMode(port, kCGBlendModeMultiply);
        expect(multiplies(port), "the CGContext multiplies");
        [rep drawInRect: NSMakeRect(0, 0, 2, 2) fromRect: NSZeroRect operation: NSCompositingOperationSourceOver fraction: 1
         respectFlipped: NO hints: nil];
        expect(multiplies(port), "and still does after an image representation was drawn");
        CIImage *coreImage = [[[CIImage alloc] initWithBitmapImageRep: rep] autorelease];
        [coreImage drawInRect: NSMakeRect(0, 0, 2, 2) fromRect: NSMakeRect(0, 0, 2, 2) operation: NSCompositingOperationSourceOver
                 fraction: 1];
        expect(multiplies(port), "and after a CIImage was drawn");
        CGContextRestoreGState(port);

        [NSGraphicsContext restoreGraphicsState];
        CGContextRelease(port);
    }
    printf("%s\n", failures ? "FAILED" : "PASSED");
    return failures != 0;
}
