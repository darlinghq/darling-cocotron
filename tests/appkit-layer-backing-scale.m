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
static int drawCount;
static int drawsAtNotification = -1;

@interface Observer : NSObject
@end
@implementation Observer
- (void) changed: (NSNotification *) note {
    if (drawsAtNotification < 0)
        drawsAtNotification = drawCount;
    printf("NOTIFY backing scale changed, draws so far %d\n", drawCount);
}
@end

@interface ProbeView : NSView
@end
@implementation ProbeView
- (void) drawRect: (NSRect) rect {
    CGContextRef context = [[NSGraphicsContext currentContext] graphicsPort];
    drawCount++;
    printf("DRAW %d window scale %g\n", drawCount, [[self window] backingScaleFactor]);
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
        Observer *observer = [Observer new];
        [[NSNotificationCenter defaultCenter] addObserver: observer selector: @selector(changed:)
                                                     name: NSWindowDidChangeBackingPropertiesNotification object: window];
        [window orderFront: nil];
        // The Wayland backend learns the output scale from wl_surface.enter after the window maps, so wait for it.
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5];
        while ([window backingScaleFactor] != expected && [until timeIntervalSinceNow] > 0) {
            NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                                untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode
                                                  dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
        }
        // No explicit redisplay: the scale change itself must make the layer-backed view draw again.
        NSDate *settle = [NSDate dateWithTimeIntervalSinceNow: 1];
        while ([settle timeIntervalSinceNow] > 0) {
            NSEvent *event = [NSApp nextEventMatchingMask: NSAnyEventMask
                                                untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                                   inMode: NSDefaultRunLoopMode
                                                  dequeue: YES];
            if (event)
                [NSApp sendEvent: event];
        }
        if (drawCount == 0) {
            printf("FAIL the view never drew\n");
            failures++;
        }
        if (expected != 1) {
            if (drawsAtNotification < 0) {
                printf("FAIL precondition: the scale never changed\n");
                failures++;
            } else if (drawsAtNotification == 0) {
                printf("FAIL precondition: no draw before the scale change\n");
                failures++;
            } else if (drawCount <= drawsAtNotification) {
                printf("FAIL no draw after the scale change (%d draws, %d at the notification)\n", drawCount, drawsAtNotification);
                failures++;
            }
        }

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
