// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
// A layer-backed view whose -makeBackingLayer returns its own CALayer and whose -wantsUpdateLayer is YES invalidates
// that layer once per display cycle: -setNeedsDisplay: invalidates it, and the display pass must not invalidate it
// again (the layer would be displayed twice). Needs a display (X11 or Wayland).
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what) {
    fprintf(stderr, "%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

@interface CountingLayer : CALayer { @public int displays, invalidations; }
@end
@implementation CountingLayer
- (void) display { displays++; }
- (void) setNeedsDisplay { invalidations++; [super setNeedsDisplay]; }
@end

static int updateLayerCalls;
@interface UpdateLayerView : NSView
@end
@implementation UpdateLayerView
- (CALayer *) makeBackingLayer { return [CountingLayer layer]; }
- (BOOL) wantsUpdateLayer { return YES; }
- (void) updateLayer { updateLayerCalls++; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
        [root setWantsLayer: YES];
        UpdateLayerView *v = [[UpdateLayerView alloc] initWithFrame: NSMakeRect(10, 10, 100, 50)];
        [v setWantsLayer: YES];
        [v setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        [root addSubview: v];
        [window setContentView: root];
        [window makeKeyAndOrderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.5]];

        CountingLayer *layer = (CountingLayer *) [v layer];
        expect([layer isKindOfClass: [CountingLayer class]], "the view has the custom layer");
        [layer displayIfNeeded];
        layer->displays = 0;
        layer->invalidations = 0;
        updateLayerCalls = 0;
        [v setNeedsDisplay: YES];
        [window displayIfNeeded];
        [layer displayIfNeeded];
        [layer displayIfNeeded];
        fprintf(stderr, "displays: %d invalidations: %d updateLayer: %d\n", layer->displays, layer->invalidations,
                updateLayerCalls);
        expect(updateLayerCalls >= 1, "the display pass ran -updateLayer");
        expect(layer->invalidations == 1, "the layer is invalidated once per cycle");
        expect(layer->displays == 1, "the layer displays once per cycle");
    }
    return failures ? 1 : 0;
}
