// Copyright (C) 2026 Lubos Dolezel
//
// Ordering a window in (makeKeyAndOrderFront:, orderFront:, orderWindow:relativeTo:)
// marks it visible with viewsNeedDisplay == YES and defers -layout and -drawRect:
// until the run loop spins. Matches macOS 26.7.3 (x86_64) black-box behavior.
// Build: clang -fno-objc-arc appkit-window-order-deferred-display.m -framework AppKit -framework Foundation
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(name, cond) do { if (cond) printf("PASS %s\n", name); else { printf("FAIL %s\n", name); ++failures; } fflush(stdout); } while (0)

@interface OrderProbeView : NSView {
    NSString *_label;
    int _layoutCalls;
    int _drawCalls;
}
@property (nonatomic, copy) NSString *label;
@property (nonatomic) int layoutCalls;
@property (nonatomic) int drawCalls;
@end

@implementation OrderProbeView
@synthesize label = _label;
@synthesize layoutCalls = _layoutCalls;
@synthesize drawCalls = _drawCalls;

- (void)dealloc {
    [_label release];
    [super dealloc];
}

- (void)layout {
    _layoutCalls++;
    [super layout];
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    _drawCalls++;
}
@end

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static NSWindow *makeWindow(NSString *label, BOOL defer, BOOL wantsLayer, OrderProbeView **outView) {
    NSRect frame = NSMakeRect(-10000, -10000, 200, 200);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable;
    NSWindow *win = [[NSWindow alloc] initWithContentRect:frame
                                                styleMask:style
                                                  backing:NSBackingStoreBuffered
                                                    defer:defer];
    [win setAlphaValue:0.0];
    [win setReleasedWhenClosed:NO];
    OrderProbeView *view = [[OrderProbeView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)];
    [view setLabel:label];
    [view setWantsLayer:wantsLayer];
    [win setContentView:view];
    [view release];
    *outView = view;
    return win;
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    // Case A: defer=NO, wantsLayer=NO, makeKeyAndOrderFront:
    OrderProbeView *va = nil;
    NSWindow *wa = makeWindow(@"A", NO, NO, &va);
    CHECK("A: initial layout=0 draw=0", va.layoutCalls == 0 && va.drawCalls == 0);
    [wa makeKeyAndOrderFront:nil];
    CHECK("A: makeKeyAndOrderFront defers layout/draw",
          va.layoutCalls == 0 && va.drawCalls == 0 && [wa isVisible] && [wa viewsNeedDisplay]);
    spin(0.2);
    CHECK("A: run loop spin runs layout/draw",
          va.layoutCalls >= 1 && va.drawCalls >= 1 && ![wa viewsNeedDisplay]);

    // Case B: defer=YES, wantsLayer=NO, orderFront:
    OrderProbeView *vb = nil;
    NSWindow *wb = makeWindow(@"B", YES, NO, &vb);
    [wb orderFront:nil];
    CHECK("B: orderFront defers layout/draw",
          vb.layoutCalls == 0 && vb.drawCalls == 0 && [wb isVisible] && [wb viewsNeedDisplay]);
    spin(0.2);
    CHECK("B: run loop spin runs layout/draw",
          vb.layoutCalls >= 1 && vb.drawCalls >= 1 && ![wb viewsNeedDisplay]);

    // Case C: defer=NO, wantsLayer=YES, makeKeyAndOrderFront:
    OrderProbeView *vc = nil;
    NSWindow *wc = makeWindow(@"C", NO, YES, &vc);
    [wc makeKeyAndOrderFront:nil];
    CHECK("C: wantsLayer makeKeyAndOrderFront defers layout/draw",
          vc.layoutCalls == 0 && vc.drawCalls == 0 && [wc isVisible] && [wc viewsNeedDisplay]);
    spin(0.2);
    CHECK("C: run loop spin runs layout/draw",
          vc.layoutCalls >= 1 && vc.drawCalls >= 1 && ![wc viewsNeedDisplay]);

    // Case D: re-order-in via orderWindow:NSWindowAbove relativeTo:0
    [wa orderOut:nil];
    int l0 = va.layoutCalls;
    int d0 = va.drawCalls;
    [va setNeedsDisplay:YES];
    [va setNeedsLayout:YES];
    [wa orderWindow:NSWindowAbove relativeTo:0];
    CHECK("D: orderWindow re-order-in defers layout/draw",
          va.layoutCalls == l0 && va.drawCalls == d0 && [wa isVisible] && [wa viewsNeedDisplay]);
    spin(0.2);
    CHECK("D: run loop spin runs re-order-in layout/draw",
          va.layoutCalls > l0 && va.drawCalls > d0 && ![wa viewsNeedDisplay]);

    // Case E: making another window key does not draw the one that loses the key status either.
    OrderProbeView *ve = nil, *vf = nil;
    NSWindow *we = makeWindow(@"E", NO, NO, &ve);
    NSWindow *wf = makeWindow(@"F", NO, NO, &vf);
    [we makeKeyAndOrderFront:nil];
    [wf makeKeyAndOrderFront:nil];
    CHECK("E: a second makeKeyAndOrderFront draws neither window",
          ve.layoutCalls == 0 && ve.drawCalls == 0 && vf.layoutCalls == 0 && vf.drawCalls == 0);
    spin(0.2);
    CHECK("E: run loop spin draws both", ve.drawCalls >= 1 && vf.drawCalls >= 1);
    [we close];
    [wf close];
    [we release];
    [wf release];

    // Case F: a snapshot right after ordering in sees laid out views.
    OrderProbeView *vg = nil;
    NSWindow *wg = makeWindow(@"G", NO, NO, &vg);
    [wg makeKeyAndOrderFront:nil];
    [vg cacheDisplayInRect:[vg bounds] toBitmapImageRep:[vg bitmapImageRepForCachingDisplayInRect:[vg bounds]]];
    CHECK("F: cacheDisplayInRect lays out and draws", vg.layoutCalls >= 1 && vg.drawCalls >= 1);
    [wg close];
    [wg release];

    [wa close];
    [wb close];
    [wc close];
    [wa release];
    [wb release];
    [wc release];
    [pool release];
    printf(failures ? "FAILED %d\n" : "ALL-PASS\n", failures);
    return failures ? 1 : 0;
}
