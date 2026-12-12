/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// A layer-backed view is drawn into a bitmap with the window's pixel density, and its layer says so with
// contentsScale; at 1 the layer would be scaled up on a HiDPI output and its text would look soft.
// Usage: appkit-layer-backing-scale [scale], the scale the window is expected to have (default 1; for the
// Wayland backend set the output scale in the compositor and pass it, e.g. 2). Prints PASS/FAIL.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static size_t drawnPixelsWide, drawnPixelsHigh;
static double drawnCTMScale;

@interface ProbeView : NSView
@end
@implementation ProbeView
- (void) drawRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    drawnPixelsWide = CGBitmapContextGetWidth(context);
    drawnPixelsHigh = CGBitmapContextGetHeight(context);
    CGAffineTransform ctm = CGContextGetCTM(context);
    drawnCTMScale = fabs(ctm.a);
    [[NSColor whiteColor] set];
    NSRectFill([self bounds]);
    [@"Text" drawAtPoint: NSMakePoint(4, 4)
          withAttributes: @{NSFontAttributeName: [NSFont userFixedPitchFontOfSize: 11]}];
}
@end

int main(int argc, char **argv) {
    double expected = argc > 1 ? atof(argv[1]) : 1;
    int failures = 0;
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 120, 60)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        ProbeView *view = [[ProbeView alloc] initWithFrame: NSMakeRect(0, 0, 120, 60)];
        [view setWantsLayer: YES];
        [window setContentView: view];
        [window orderFront: nil];
        [view display];

        double scale = [window backingScaleFactor];
        if (scale != expected) {
            printf("FAIL window backingScaleFactor %g, expected %g\n", scale, expected);
            failures++;
        }
        if (drawnPixelsWide != (size_t) lround(120 * scale) || drawnPixelsHigh != (size_t) lround(60 * scale)) {
            printf("FAIL drawRect bitmap %zux%zu, expected %gx%g\n", drawnPixelsWide, drawnPixelsHigh, 120 * scale, 60 * scale);
            failures++;
        }
        if (fabs(drawnCTMScale - scale) > 1e-6) {
            printf("FAIL drawRect CTM scale %g, expected %g\n", drawnCTMScale, scale);
            failures++;
        }
        if (fabs([[view layer] contentsScale] - scale) > 1e-6) {
            printf("FAIL layer contentsScale %g, expected %g\n", [[view layer] contentsScale], scale);
            failures++;
        }
        CGImageRef image = (CGImageRef) [[view layer] contents];
        if (image == NULL || CGImageGetWidth(image) != drawnPixelsWide) {
            printf("FAIL layer contents width %zu, expected %zu\n", image ? CGImageGetWidth(image) : 0, drawnPixelsWide);
            failures++;
        }
    }
    printf(failures ? "FAIL\n" : "PASS\n");
    return failures != 0;
}
