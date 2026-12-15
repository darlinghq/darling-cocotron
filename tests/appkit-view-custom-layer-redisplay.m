// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
// Any view with a custom layer (not AppKit's NSViewBackingLayer), whether installed via -makeBackingLayer or
// -setLayer: (before or after -setWantsLayer:YES, as SwiftUI's CGDrawingView and RenderBox views do), drives
// layer invalidation according to layerContentsRedrawPolicy (observed on macOS 26.1):
//   - default policy: OnSetNeedsDisplay before a custom layer, Never once a custom layer is installed;
//   - Never: -setNeedsDisplay:, -setNeedsDisplayInRect:, -setFrameSize: leave the layer untouched;
//   - OnSetNeedsDisplay: -setNeedsDisplay: and -setNeedsDisplayInRect: dirty the layer; -setFrameSize: does not;
//   - DuringViewResize / BeforeViewResize: -setNeedsDisplay:, -setNeedsDisplayInRect:, and -setFrameSize: dirty it.
// Moving the origin alone or resizing a child does not dirty the layer. The backing layer AppKit makes is redrawn
// through NSView rather than -[CALayer setNeedsDisplay]. Needs no window server.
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

static NSView *makeCustomView(int mode, CountingLayer **outLayer) {
    NSView *v;
    CountingLayer *l;
    if (mode == 0) {
        v = [[[CustomLayerView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [v setWantsLayer: YES];
        l = (CountingLayer *) [v layer];
    } else if (mode == 1) {
        // wantsLayer=YES then setLayer:custom (the order SwiftUI's CGDrawingView uses)
        v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [v setWantsLayer: YES];
        l = [CountingLayer layer];
        [v setLayer: l];
    } else {
        // setLayer:custom then wantsLayer=YES (layer-hosting order)
        v = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        l = [CountingLayer layer];
        [v setLayer: l];
        [v setWantsLayer: YES];
    }
    *outLayer = l;
    return v;
}

static void checkMatrix(int mode, const char *tag) {
    CountingLayer *layer = nil;
    NSView *v = makeCustomView(mode, &layer);
    char msg[200];

    snprintf(msg, sizeof msg, "%s: has custom layer", tag);
    expect([layer isKindOfClass: [CountingLayer class]], msg);
    snprintf(msg, sizeof msg, "%s: default policy after custom layer is Never", tag);
    expect([v layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever, msg);
    snprintf(msg, sizeof msg, "%s: layer starts clean", tag);
    expect(![layer needsDisplay], msg);

    struct { NSViewLayerContentsRedrawPolicy pol; const char *name; BOOL onSet; BOOL onRect; BOOL onResize; } rows[] = {
        { NSViewLayerContentsRedrawNever,            "Never",            NO,  NO,  NO  },
        { NSViewLayerContentsRedrawOnSetNeedsDisplay,"OnSetNeedsDisplay",YES, YES, NO  },
        { NSViewLayerContentsRedrawDuringViewResize, "DuringViewResize", YES, YES, YES },
        { NSViewLayerContentsRedrawBeforeViewResize, "BeforeViewResize", YES, YES, YES },
    };
    CGFloat w = 100;
    for (size_t i = 0; i < sizeof(rows) / sizeof(rows[0]); i++) {
        [v setLayerContentsRedrawPolicy: rows[i].pol];
        [layer displayIfNeeded];

        int before = layer->displays;
        [v setNeedsDisplay: YES];
        snprintf(msg, sizeof msg, "%s/%s: setNeedsDisplay:YES -> %d", tag, rows[i].name, rows[i].onSet);
        expect([layer needsDisplay] == rows[i].onSet, msg);
        [layer displayIfNeeded];
        snprintf(msg, sizeof msg, "%s/%s: displayIfNeeded runs %d", tag, rows[i].name, rows[i].onSet);
        expect(layer->displays == before + (rows[i].onSet ? 1 : 0), msg);

        [v setNeedsDisplayInRect: NSMakeRect(10, 10, 20, 20)];
        snprintf(msg, sizeof msg, "%s/%s: setNeedsDisplayInRect: -> %d", tag, rows[i].name, rows[i].onRect);
        expect([layer needsDisplay] == rows[i].onRect, msg);
        [layer displayIfNeeded];

        w += 10;
        [v setFrameSize: NSMakeSize(w, w)];
        snprintf(msg, sizeof msg, "%s/%s: setFrameSize: -> %d", tag, rows[i].name, rows[i].onResize);
        expect([layer needsDisplay] == rows[i].onResize, msg);
        [layer displayIfNeeded];

        [v setFrameOrigin: NSMakePoint(w, 0)];
        snprintf(msg, sizeof msg, "%s/%s: setFrameOrigin: does not dirty layer", tag, rows[i].name);
        expect(![layer needsDisplay], msg);
    }
}

int main(void) {
    @autoreleasepool {
        NSView *plain = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        expect([plain layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "plain view starts with OnSetNeedsDisplay");
        [plain setWantsLayer: YES];
        expect([plain layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "plain view keeps OnSetNeedsDisplay after wantsLayer=YES");
        [[plain layer] displayIfNeeded];
        [plain setNeedsDisplay: YES];
        expect(![[plain layer] needsDisplay], "the backing layer AppKit makes is not invalidated");

        CustomLayerView *mbInit = [[[CustomLayerView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        expect([mbInit layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "makeBackingLayer view starts with OnSetNeedsDisplay before wantsLayer=YES");

        checkMatrix(0, "makeBackingLayer");
        checkMatrix(1, "wantsLayer+setLayer");
        checkMatrix(2, "setLayer+wantsLayer");

        // A hosted layer with default policy (Never) keeps its client contents across resize and invalidation.
        NSView *hosting = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        CountingLayer *hosted = [CountingLayer layer];
        [hosting setLayer: hosted];
        [hosting setWantsLayer: YES];
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, 1, 1, 8, 4, cs, (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
        CGImageRef img = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);
        CGColorSpaceRelease(cs);
        [hosted setContents: (id) img];
        [hosted displayIfNeeded];
        [hosting setFrameSize: NSMakeSize(60, 60)];
        [hosting setNeedsDisplay: YES];
        [hosting setNeedsDisplayInRect: NSMakeRect(0, 0, 5, 5)];
        expect(![hosted needsDisplay], "default hosted layer is not invalidated by the view");
        expect([hosted contents] == (id) img, "default hosted layer keeps its contents");
        CGImageRelease(img);

        // Resizing a subview does not invalidate a custom-layer superview even under DuringViewResize.
        NSView *parent = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [parent setWantsLayer: YES];
        CountingLayer *parentLayer = [CountingLayer layer];
        [parent setLayer: parentLayer];
        [parent setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawDuringViewResize];
        NSView *child = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)] autorelease];
        [parent addSubview: child];
        [parentLayer displayIfNeeded];
        [child setFrameSize: NSMakeSize(30, 30)];
        expect(![parentLayer needsDisplay], "resizing a subview does not dirty the superview's custom layer");

        // Explicit policy set before installing a custom layer is preserved.
        NSView *pre = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [pre setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        [pre setWantsLayer: YES];
        CountingLayer *preLayer = [CountingLayer layer];
        [pre setLayer: preLayer];
        expect([pre layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "explicit policy set before setLayer: is preserved");
        [preLayer displayIfNeeded];
        [pre setNeedsDisplay: YES];
        expect([preLayer needsDisplay], "explicit pre-setLayer: policy invalidates layer on setNeedsDisplay:");

        // Keyed archive round-trip: default view stays unpinned; explicit policy is preserved.
        NSData *plainData = [NSKeyedArchiver archivedDataWithRootObject: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease]];
        NSView *unarchivedPlain = [NSKeyedUnarchiver unarchiveObjectWithData: plainData];
        [unarchivedPlain setWantsLayer: YES];
        [unarchivedPlain setLayer: [CountingLayer layer]];
        expect([unarchivedPlain layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "unarchived plain view still defaults to Never when given a custom layer");

        NSView *explicitView = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
        [explicitView setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawBeforeViewResize];
        NSData *explicitData = [NSKeyedArchiver archivedDataWithRootObject: explicitView];
        NSView *unarchivedExplicit = [NSKeyedUnarchiver unarchiveObjectWithData: explicitData];
        [unarchivedExplicit setWantsLayer: YES];
        [unarchivedExplicit setLayer: [CountingLayer layer]];
        expect([unarchivedExplicit layerContentsRedrawPolicy] == NSViewLayerContentsRedrawBeforeViewResize,
               "unarchived view with explicit policy preserves it across setLayer:");
    }
    return failures ? 1 : 0;
}
