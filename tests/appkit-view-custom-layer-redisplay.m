// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
// A layer-backed view whose -makeBackingLayer returns its own CALayer subclass (as SwiftUI's drawing views and Metal
// blit layers do) draws through that layer, so -setNeedsDisplay: and -setNeedsDisplayInRect: on the view must
// invalidate the layer, or it is never displayed. Unless layerContentsRedrawPolicy is NSViewLayerContentsRedrawNever
// (leave the layer's contents alone), and not for the backing layer AppKit makes, which is redrawn through the view.
// Needs no window server.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what) {
    fprintf(stderr, "%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

@interface CountingLayer : CALayer { @public int displays; }
@end
@implementation CountingLayer
- (void) display { displays++; }
@end

@interface CustomLayerView : NSView
@end
@implementation CustomLayerView
- (CALayer *) makeBackingLayer { return [CountingLayer layer]; }
@end

static CustomLayerView *makeView(void) {
    CustomLayerView *v = [[[CustomLayerView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
    [v setWantsLayer: YES];
    [[v layer] displayIfNeeded];
    return v;
}

int main(void) {
    @autoreleasepool {
        CustomLayerView *v = makeView();
        CountingLayer *layer = (CountingLayer *) [v layer];
        expect([layer isKindOfClass: [CountingLayer class]], "the view has the custom layer");
        expect(![layer needsDisplay], "the layer starts clean");
        [v setNeedsDisplay: YES];
        expect([layer needsDisplay], "setNeedsDisplay:YES invalidates the custom layer");
        int before = layer->displays;
        [layer displayIfNeeded];
        expect(layer->displays == before + 1, "the layer is displayed in the next cycle");

        [v setNeedsDisplayInRect: NSMakeRect(10, 10, 20, 20)];
        expect([layer needsDisplay], "setNeedsDisplayInRect: invalidates the custom layer");
        [layer displayIfNeeded];

        [v setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        [v setNeedsDisplay: YES];
        expect([layer needsDisplay], "policy OnSetNeedsDisplay invalidates the layer");
        [layer displayIfNeeded];

        [v setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawNever];
        [v setNeedsDisplay: YES];
        [v setNeedsDisplayInRect: NSMakeRect(0, 0, 5, 5)];
        expect(![layer needsDisplay], "policy Never leaves the layer alone");

        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [plain setWantsLayer: YES];
        [[plain layer] displayIfNeeded];
        [plain setNeedsDisplay: YES];
        expect(![[plain layer] needsDisplay], "the backing layer AppKit makes is not invalidated");

        // A layer-hosting view's layer (-setLayer:) belongs to the client: its contents are kept.
        NSView *hosting = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        CountingLayer *hosted = [CountingLayer layer];
        [hosting setLayer: hosted];
        [hosting setWantsLayer: YES];
        id image = (id) CGBitmapContextCreateImage(CGBitmapContextCreate(NULL, 1, 1, 8, 4, CGColorSpaceCreateDeviceRGB(),
                                                  (CGBitmapInfo) kCGImageAlphaPremultipliedLast));
        [hosted setContents: image];
        [hosted displayIfNeeded];
        [hosting setFrameSize: NSMakeSize(60, 60)];
        [hosting setNeedsDisplay: YES];
        [hosting setNeedsDisplayInRect: NSMakeRect(0, 0, 5, 5)];
        expect(![hosted needsDisplay], "a hosted layer is not invalidated by the view");
        expect([hosted contents] == image, "a hosted layer keeps its contents");
    }
    return failures ? 1 : 0;
}
