// CFLAGS: -framework Foundation -framework AppKit -framework QuartzCore
// Any view with a custom layer (not AppKit's NSViewBackingLayer), whether installed via -makeBackingLayer or
// -setLayer: (before or after -setWantsLayer:YES, as SwiftUI's CGDrawingView and RenderBox views do), drives
// layer invalidation according to layerContentsRedrawPolicy (observed on macOS 26.1):
//   - default policy: OnSetNeedsDisplay for a plain view, Never once a custom layer is installed;
//   - Never: -setNeedsDisplay:, -setNeedsDisplayInRect:, -setFrameSize: leave the layer untouched;
//   - OnSetNeedsDisplay: -setNeedsDisplay: and -setNeedsDisplayInRect: dirty the layer; -setFrameSize: does not;
//   - DuringViewResize / BeforeViewResize: -setNeedsDisplay:, -setNeedsDisplayInRect:, and -setFrameSize: dirty it.
// GUESS: moving the origin alone or resizing a child does not dirty the layer (P14 only tested -setFrameSize:). The backing layer AppKit makes is redrawn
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

@interface DrawRectView : NSView
@end
@implementation DrawRectView
- (void) drawRect: (NSRect) r {
}
@end

@interface DrawRectCustomView : NSView
@end
@implementation DrawRectCustomView
- (void) drawRect: (NSRect) r {
}
- (CALayer *) makeBackingLayer { return [CountingLayer layer]; }
@end

@interface DrawRectUpdateLayerView : NSView
@end
@implementation DrawRectUpdateLayerView
- (void) drawRect: (NSRect) r {
}
- (BOOL) wantsUpdateLayer {
    return YES;
}
- (void) updateLayer {
}
@end

@interface UpdateLayerView : NSView
@end
@implementation UpdateLayerView
- (BOOL) wantsUpdateLayer {
    return YES;
}
- (void) updateLayer {
}
@end

@interface CustomUpdateLayerView : NSView
@end
@implementation CustomUpdateLayerView
- (CALayer *) makeBackingLayer { return [CountingLayer layer]; }
- (BOOL) wantsUpdateLayer {
    return YES;
}
- (void) updateLayer {
}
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

        // The same holds for a layer an overridden -makeBackingLayer supplies when wantsLayer is set (macOS 26.7.3).
        CustomLayerView *mbExplicit = [[[CustomLayerView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [mbExplicit setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawBeforeViewResize];
        [mbExplicit setWantsLayer: YES];
        expect([mbExplicit layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "explicit policy set before a makeBackingLayer custom layer is dropped");
        [mbExplicit setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawBeforeViewResize];
        expect([mbExplicit layerContentsRedrawPolicy] == NSViewLayerContentsRedrawBeforeViewResize,
               "explicit policy set afterwards stays");

        // A policy set before installing a custom layer is dropped by -setLayer: (observed on macOS 26.7.3: the view reads Never);
        // one set after it stays.
        NSView *pre = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [pre setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        [pre setWantsLayer: YES];
        CountingLayer *preLayer = [CountingLayer layer];
        [pre setLayer: preLayer];
        expect([pre layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "explicit policy set before setLayer: is dropped");
        [pre setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        expect([pre layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "explicit policy set after setLayer: stays");
        [preLayer displayIfNeeded];
        [pre setNeedsDisplay: YES];
        expect([preLayer needsDisplay], "explicit post-setLayer: policy invalidates layer on setNeedsDisplay:");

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
        expect([unarchivedExplicit layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "unarchived view with explicit policy drops it at setLayer: like any view");

        // F1 (probe X59): defaults by view kind, before and after wantsLayer=YES.
        DrawRectView *dr = [[[DrawRectView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        expect([dr layerContentsRedrawPolicy] == NSViewLayerContentsRedrawDuringViewResize,
               "drawRect: view starts with DuringViewResize");
        [dr setWantsLayer: YES];
        expect([dr layerContentsRedrawPolicy] == NSViewLayerContentsRedrawDuringViewResize,
               "drawRect: view keeps DuringViewResize after wantsLayer=YES");
        expect([[dr layer] isKindOfClass: NSClassFromString(@"NSViewBackingLayer")],
               "drawRect: view keeps AppKit's backing layer");
        UpdateLayerView *ul = [[[UpdateLayerView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [ul setWantsLayer: YES];
        expect([ul layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "wantsUpdateLayer view reads OnSetNeedsDisplay after wantsLayer=YES");
        CustomUpdateLayerView *cu = [[[CustomUpdateLayerView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        expect([cu layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "makeBackingLayer+wantsUpdateLayer view starts with OnSetNeedsDisplay");
        [cu setWantsLayer: YES];
        expect([cu layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "makeBackingLayer+wantsUpdateLayer view reads Never after wantsLayer=YES");

        // P13: a drawRect: view with a custom layer reads Never (makeBackingLayer, and setLayer: in both orders).
        NSRect r50 = NSMakeRect(0, 0, 50, 50);
        DrawRectCustomView *drMb = [[[DrawRectCustomView alloc] initWithFrame: r50] autorelease];
        [drMb setWantsLayer: YES];
        expect([drMb layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "drawRect: view with makeBackingLayer layer reads Never");
        DrawRectView *drSet1 = [[[DrawRectView alloc] initWithFrame: r50] autorelease];
        [drSet1 setWantsLayer: YES];
        [drSet1 setLayer: [CountingLayer layer]];
        expect([drSet1 layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "drawRect: view with wantsLayer then setLayer: reads Never");
        DrawRectView *drSet2 = [[[DrawRectView alloc] initWithFrame: r50] autorelease];
        [drSet2 setLayer: [CountingLayer layer]];
        [drSet2 setWantsLayer: YES];
        expect([drSet2 layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "drawRect: view with setLayer: then wantsLayer reads Never");

        // SDK NSView.h: wantsUpdateLayer YES defaults to OnSetNeedsDisplay even when drawRect: is overridden.
        DrawRectUpdateLayerView *dru = [[[DrawRectUpdateLayerView alloc] initWithFrame: r50] autorelease];
        [dru setWantsLayer: YES];
        expect([dru layerContentsRedrawPolicy] == NSViewLayerContentsRedrawOnSetNeedsDisplay,
               "drawRect:+wantsUpdateLayer view reads OnSetNeedsDisplay");

        // F2 (probe X59): a fresh makeBackingLayer layer under the default Never policy is clean and never displayed
        // (GUESS: the probe window was not shown, so this says nothing about a visible window).
        CustomLayerView *fresh = [[[CustomLayerView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
        [fresh setWantsLayer: YES];
        CountingLayer *freshLayer = (CountingLayer *) [fresh layer];
        expect(![freshLayer needsDisplay], "fresh makeBackingLayer layer is not marked needsDisplay");
        [freshLayer displayIfNeeded];
        [fresh setNeedsDisplay: YES];
        [freshLayer displayIfNeeded];
        expect(freshLayer->displays == 0 && ![freshLayer needsDisplay],
               "fresh makeBackingLayer layer is never displayed, even after setNeedsDisplay:");

        // F3: an archived explicit policy is dropped when a hosted layer is installed (as -setLayer: does on macOS); one set
        // afterwards drives invalidation. A default drawRect: view keeps its default.
        NSView *onSetView = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
        [onSetView setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        NSView *hostedOnSet = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: onSetView]];
        CountingLayer *hostLayer = [CountingLayer layer];
        [hostedOnSet setLayer: hostLayer];
        [hostedOnSet setWantsLayer: YES];
        expect([hostedOnSet layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "archived explicit policy is dropped when the hosted layer is installed");
        [hostedOnSet setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawOnSetNeedsDisplay];
        [hostLayer displayIfNeeded];
        [hostedOnSet setNeedsDisplay: YES];
        expect([hostLayer needsDisplay], "explicit OnSetNeedsDisplay set after hosting dirties the hosted layer");

        DrawRectView *drNever = [[[DrawRectView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease];
        [drNever setLayerContentsRedrawPolicy: NSViewLayerContentsRedrawNever];
        NSView *drNeverBack = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: drNever]];
        expect([drNeverBack layerContentsRedrawPolicy] == NSViewLayerContentsRedrawNever,
               "archived explicit Never on a drawRect: view stays Never");
        NSView *drDefault = [NSKeyedUnarchiver unarchiveObjectWithData:
                [NSKeyedArchiver archivedDataWithRootObject: [[[DrawRectView alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)] autorelease]]];
        expect([drDefault layerContentsRedrawPolicy] == NSViewLayerContentsRedrawDuringViewResize,
               "archived default drawRect: view still defaults to DuringViewResize");
    }
    return failures ? 1 : 0;
}
