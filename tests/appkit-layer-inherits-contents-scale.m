// Copyright (C) 2026 Darling contributors
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdio.h>

// layer:shouldInheritContentsScale:fromWindow: (NSViewLayerContentScaleDelegate): when the backing scale of a window changes,
// the delegate of every layer in the window's layer trees that has the method is asked once, with the new scale and the
// window, and the layer takes the scale when the answer is YES. A layer whose delegate says NO, a layer without a delegate
// or with one that has no such method keeps its scale, and the delegate of a layer whose contents are an NSImage is not
// asked. Nobody is asked when the scale stays the same.
// The change of the scale is simulated as in appkit-window-backing-properties.m. Darling only; skipped on macOS.

static CGFloat reportedScale = 1.0;
static int failures;

static void expectTrue(BOOL ok, const char *what) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static CGFloat reportedScaleImp(id self, SEL _cmd) {
    return reportedScale;
}

@interface ScaleAnswer : NSObject <NSViewLayerContentScaleDelegate> {
@public
    BOOL answer;
    int asked;
    CGFloat scale;
    CALayer *layer;
    NSWindow *window;
}
@end
@implementation ScaleAnswer
- (BOOL) layer: (CALayer *) aLayer shouldInheritContentsScale: (CGFloat) newScale fromWindow: (NSWindow *) aWindow {
    asked++;
    layer = aLayer;
    scale = newScale;
    window = aWindow;
    return answer;
}
@end

@interface NSWindow (LayerScaleTest)
- (id) platformWindow;
- (void) platformWindow: (id) window didChangeBackingScaleFrom: (CGFloat) oldScale;
@end

static ScaleAnswer *addLayer(CALayer *parent, BOOL answer) {
    ScaleAnswer *delegate = [ScaleAnswer new];
    delegate->answer = answer;
    CALayer *layer = [CALayer layer];
    [layer setDelegate: (id) delegate];
    [parent addSublayer: layer];
    delegate->layer = layer;
    return delegate;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 200, 150)
                                                       styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        if (![window respondsToSelector: @selector(platformWindow)]) {
            puts("SKIP: no platform window (macOS)");
            return 0;
        }
        id platform = [window platformWindow];
        Method method = class_getInstanceMethod([platform class], @selector(backingScaleFactor));
        if (platform == nil || method == NULL) {
            puts("SKIP: the platform window has no backingScaleFactor");
            return 0;
        }
        method_setImplementation(method, (IMP) reportedScaleImp);

        // A layer-backed view in another one, and a view that hosts a layer of its own beside them.
        NSView *backed = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        NSView *inner = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        NSView *hosting = [[NSView alloc] initWithFrame: NSMakeRect(100, 0, 100, 100)];
        [backed addSubview: inner];
        [backed setWantsLayer: YES];
        [inner setWantsLayer: YES];
        CALayer *hosted = [CALayer layer];
        [hosting setLayer: hosted];
        [hosting setWantsLayer: YES];
        [[window contentView] addSubview: backed];
        [[window contentView] addSubview: hosting];

        ScaleAnswer *yes = addLayer([backed layer], YES), *below = addLayer(yes->layer, YES), *no = addLayer([backed layer], NO);
        ScaleAnswer *inInner = addLayer([inner layer], YES), *inHosted = addLayer(hosted, YES), *image = addLayer(hosted, YES);
        [image->layer setContents: [[[NSImage alloc] initWithSize: NSMakeSize(4, 4)] autorelease]];
        CALayer *without = [CALayer layer], *silent = [CALayer layer];
        [silent setDelegate: (id) [NSObject new]];
        [hosted addSublayer: without];
        [hosted addSublayer: silent];

        [window platformWindow: platform didChangeBackingScaleFrom: 1.0];
        expectTrue(yes->asked == 0 && inHosted->asked == 0, "nobody is asked when the scale stays the same");

        reportedScale = 2.0;
        [window platformWindow: platform didChangeBackingScaleFrom: 1.0];
        expectTrue(yes->asked == 1 && yes->scale == 2.0 && yes->window == window, "a delegate is asked once, with the new scale and the window");
        expectTrue([yes->layer contentsScale] == 2.0, "the layer takes the scale after YES");
        expectTrue(below->asked == 1 && [below->layer contentsScale] == 2.0, "a layer below another one");
        expectTrue(inInner->asked == 1 && [inInner->layer contentsScale] == 2.0, "a layer in the layer of a subview");
        expectTrue(inHosted->asked == 1 && [inHosted->layer contentsScale] == 2.0, "a layer in a layer that a view hosts");
        expectTrue(no->asked == 1 && [no->layer contentsScale] == 1.0, "the layer keeps its scale after NO");
        expectTrue([without contentsScale] == 1.0, "a layer without a delegate keeps its scale");
        expectTrue([silent contentsScale] == 1.0, "a layer whose delegate has no such method keeps its scale");
        expectTrue(image->asked == 0, "the delegate of a layer that shows an NSImage is not asked");
        [window close];
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
