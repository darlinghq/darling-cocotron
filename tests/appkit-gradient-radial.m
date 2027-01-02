// NSGradient's radial drawing, its drawing options and its color space, checked
// in a bitmap. The colors are the gradient's own, so no window server is needed.
// Prints PASS, or FAIL lines and exit status 1.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

#define SIDE 65

static int failures;
static NSBitmapImageRep *rep;

static void expect(const char *label, BOOL ok) {
    if (!ok) {
        printf("FAIL: %s\n", label);
        failures++;
    }
}

static void begin(void) {
    rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes: NULL pixelsWide: SIDE pixelsHigh: SIDE bitsPerSample: 8
                     samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                      colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
}

// x, y count pixels from the bottom left; alpha 0 means nothing was drawn
static void pixel(const char *label, int x, int y, double red, double blue, double alpha) {
    NSColor *color = [rep colorAtX: x y: SIDE - 1 - y];
    BOOL ok = fabs([color alphaComponent] - alpha) < 0.08;
    if (ok && alpha > 0)
        ok = fabs([color redComponent] - red) < 0.08 && fabs([color blueComponent] - blue) < 0.08;
    expect(label, ok);
}

int main(void) {
    @autoreleasepool {
        NSColor *red = [NSColor colorWithDeviceRed: 1 green: 0 blue: 0 alpha: 1];
        NSColor *blue = [NSColor colorWithDeviceRed: 0 green: 0 blue: 1 alpha: 1];
        NSGradient *gradient = [[NSGradient alloc] initWithStartingColor: red endingColor: blue];
        NSPoint mid = NSMakePoint(32.5, 32.5);
        NSRect all = NSMakeRect(0, 0, SIDE, SIDE);
        NSUInteger both = NSGradientDrawsBeforeStartingLocation | NSGradientDrawsAfterEndingLocation;
        begin();
        [gradient drawFromPoint: NSMakePoint(16, 0) toPoint: NSMakePoint(48, 0) options: 0];
        pixel("linear before, not extended", 4, 32, 0, 0, 0);
        pixel("linear after, not extended", 60, 32, 0, 0, 0);
        [gradient drawFromPoint: NSMakePoint(16, 0) toPoint: NSMakePoint(48, 0) options: both];
        pixel("linear before, extended", 4, 32, 1, 0, 1);
        pixel("linear after, extended", 60, 32, 0, 1, 1);
        begin();
        [gradient drawFromCenter: mid radius: 10 toCenter: mid radius: 30 options: 0];
        pixel("ring inside", 32, 32, 0, 0, 0);
        pixel("ring half way", 52, 32, 0.5, 0.5, 1);
        pixel("ring outside", 64, 64, 0, 0, 0);
        [gradient drawFromCenter: mid radius: 10 toCenter: mid radius: 30 options: both];
        pixel("ring extended inside", 32, 32, 1, 0, 1);
        pixel("ring extended outside", 64, 64, 0, 1, 1);
        begin();
        [gradient drawFromCenter: mid radius: 30 toCenter: mid radius: 0 options: 0];
        pixel("shrinking to radius 0, center", 32, 32, 0, 1, 1);
        pixel("shrinking to radius 0, half way", 47, 32, 0.5, 0.5, 1);
        begin();
        [gradient drawFromCenter: mid radius: 0 toCenter: mid radius: 1000 options: 0];
        pixel("no ring around the start point", 35, 32, 1, 0, 1);
        begin();
        [gradient drawFromCenter: mid radius: 1000 toCenter: mid radius: 0 options: 0];
        pixel("no hole around an end radius of 0", 35, 32, 0, 1, 1);
        begin();
        [gradient drawInRect: all relativeCenterPosition: NSZeroPoint];
        pixel("centered, middle", 32, 32, 1, 0, 1);
        pixel("centered, half way", 55, 32, 0.5, 0.5, 1);
        pixel("centered, corner", 0, 0, 0, 1, 1);
        begin();
        [gradient drawInRect: all relativeCenterPosition: NSMakePoint(1, 1)];
        pixel("off center, towards the center position", 64, 64, 0.67, 0.33, 1);
        pixel("off center, away from it", 0, 0, 0, 1, 1);
        begin();
        [gradient drawInRect: NSMakeRect(0, 16, SIDE, 33) relativeCenterPosition: NSZeroPoint];
        pixel("wide rectangle, half way", 50, 32, 0.5, 0.5, 1);
        begin();
        [gradient drawInRect: NSMakeRect(16, 16, 33, 33) relativeCenterPosition: NSZeroPoint];
        pixel("rectangle clips", 4, 4, 0, 0, 0);
        [blue set];
        NSRectFill(NSMakeRect(0, 0, 8, 8));
        pixel("clip restored", 4, 4, 0, 1, 1);
        begin();
        [gradient drawInBezierPath: [NSBezierPath bezierPathWithOvalInRect: all]
             relativeCenterPosition: NSZeroPoint];
        pixel("path, middle", 32, 32, 1, 0, 1);
        pixel("path clips", 1, 1, 0, 0, 0);
        begin();
        [gradient drawInRect: NSMakeRect(8, 8, 0, 20) relativeCenterPosition: NSZeroPoint];
        [gradient drawInRect: NSMakeRect(8, 8, 20, 0) angle: 0];
        pixel("empty rectangles", 8, 8, 0, 0, 0);
        [gradient drawInRect: all angle: -90];
        pixel("negative angle, top", 32, 64, 1, 0, 1);

        [NSGraphicsContext setCurrentContext: nil];
        [gradient drawInRect: all relativeCenterPosition: NSZeroPoint];
        [gradient drawInBezierPath: [NSBezierPath bezierPathWithRect: all] angle: 45];
        [gradient drawFromCenter: mid radius: 0 toCenter: mid radius: 9 options: 0];

        CGFloat locations[2] = {0, 1};
        NSColorSpace *gray = [NSColorSpace deviceGrayColorSpace];
        NSGradient *grays = [[NSGradient alloc] initWithColors: @[ red, blue ] atLocations: locations colorSpace: gray];
        expect("color space kept", [[grays colorSpace] isEqual: gray]);
        NSColor *stop = nil;
        [grays getColor: &stop location: NULL atIndex: 1];
        expect("stop converted", [[stop colorSpace] colorSpaceModel] == NSColorSpaceModelGray);
        expect("interpolated in the space",
              [[[grays interpolatedColorAtLocation: 0.5] colorSpace] colorSpaceModel] == NSColorSpaceModelGray);
        begin();
        [grays drawInRect: all relativeCenterPosition: NSZeroPoint];
        NSColor *drawn = [rep colorAtX: 32 y: 32];
        expect("gray drawing", [drawn alphaComponent] > 0.9 &&
                                      fabs([drawn redComponent] - [drawn blueComponent]) < 0.02);

        NSColor *cmyk = [NSColor colorWithDeviceCyan: 0 magenta: 1 yellow: 1 black: 0 alpha: 1];
        begin();
        [[[NSGradient alloc] initWithStartingColor: cmyk endingColor: blue] drawInRect: all
                                                              relativeCenterPosition: NSZeroPoint];
        pixel("CMYK color", 32, 32, 1, 0, 1);
        NSGradient *unspaced = [[NSGradient alloc] initWithColors: @[ red, blue ] atLocations: locations colorSpace: nil];
        expect("nil color space is RGB", [[unspaced colorSpace] colorSpaceModel] == NSColorSpaceModelRGB);

        BOOL raised = NO;
        @try { [gradient getColor: NULL location: NULL atIndex: 2]; }
        @catch (NSException *e) { raised = YES; }
        expect("stop index out of range", raised);

        if (failures)
            return 1;
        printf("PASS\n");
        return 0;
    }
}
