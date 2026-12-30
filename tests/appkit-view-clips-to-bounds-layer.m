// Copyright (C) 2026 Darling contributors
//
// A change of -[NSView clipsToBounds] changes masksToBounds of the view's layer, and every new layer of the view gets the
// value, whatever it was set to before. masksToBounds of the layer that AppKit makes changes clipsToBounds as well; that
// of a layer from the program does not. Clip views clip from the start, also without a layer. A cornerRadius of the
// layer then rounds what the view and its subviews draw.
//
// Needs no window. All checks pass on macOS 26.7.3 (arm64).
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *name) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", name);
    failures += !ok;
}

// clips: what the view and, if it has one, its layer have to answer.
static void expectClipping(NSView *view, BOOL clips, const char *name) {
    expect([view clipsToBounds] == clips && ([view layer] == nil || [[view layer] masksToBounds] == clips), name);
}

@interface MaskingLayerView : NSView
@end

@implementation MaskingLayerView
- (CALayer *) makeBackingLayer {
    CALayer *layer = [CALayer layer];
    [layer setMasksToBounds: YES];
    return layer;
}
@end

static NSView *newView(Class class) {
    return [[class alloc] initWithFrame: NSMakeRect(0, 0, 40, 40)];
}

// Draws the layer of the view with a margin of 10 points. Gives the alpha outside its bounds, at a corner and in the middle.
static void render(NSView *view, unsigned *outside, unsigned *corner, unsigned *middle) {
    unsigned char pixels[60 * 60 * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, 60, 60, 8, 60 * 4, space,
                                                 (CGBitmapInfo) kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(context, 10, 10);
    [[view layer] renderInContext: context];
    *outside = pixels[(5 * 60 + 5) * 4 + 3];
    *corner = pixels[(11 * 60 + 11) * 4 + 3];
    *middle = pixels[(30 * 60 + 30) * 4 + 3];
    CGContextRelease(context);
    CGColorSpaceRelease(space);
}

int main(void) {
    @autoreleasepool {
        NSView *view = newView([NSView class]);
        expectClipping(view, NO, "a new view does not clip");
        [view setWantsLayer: YES];
        expectClipping(view, NO, "nor does its layer");
        [view setClipsToBounds: YES];
        expectClipping(view, YES, "clipsToBounds = YES");
        [view setClipsToBounds: NO];
        expectClipping(view, NO, "clipsToBounds = NO");
        [[view layer] setMasksToBounds: YES];
        expectClipping(view, YES, "masksToBounds = YES");
        [[view layer] setMasksToBounds: NO];
        expectClipping(view, NO, "masksToBounds = NO");
        [view release];

        view = newView([NSView class]);
        [view setClipsToBounds: YES];
        expectClipping(view, YES, "clipsToBounds = YES without a layer");
        [view setWantsLayer: YES];
        expectClipping(view, YES, "a layer made later clips");
        [[view layer] setMasksToBounds: NO];
        [view setWantsLayer: NO];
        expect([view layer] == nil, "wantsLayer = NO takes the layer away");
        expectClipping(view, NO, "the view keeps what the layer had, NO");
        [view setWantsLayer: YES];
        expectClipping(view, NO, "and gives it to the next layer");
        [[view layer] setMasksToBounds: YES];
        [view setWantsLayer: NO];
        expectClipping(view, YES, "the view keeps what the layer had, YES");
        [view release];

        view = newView([NSView class]);
        CALayer *layer = [CALayer layer];
        [layer setMasksToBounds: YES];
        [view setLayer: layer];
        [view setWantsLayer: YES];
        expectClipping(view, NO, "a layer that is set gets the value of the view");
        [layer setMasksToBounds: YES];
        expect(![view clipsToBounds] && [layer masksToBounds], "masksToBounds = YES on it leaves the view as it is");
        [view setClipsToBounds: NO];
        expect(![view clipsToBounds] && [layer masksToBounds], "clipsToBounds = NO is no change and leaves the layer");
        [view setClipsToBounds: YES];
        expectClipping(view, YES, "clipsToBounds = YES with that layer");
        [layer setMasksToBounds: NO];
        expect([view clipsToBounds] && ![layer masksToBounds], "masksToBounds = NO on it leaves the view as it is");
        [view setLayer: [CALayer layer]];
        expectClipping(view, YES, "the layer in its place gets the value of the view");
        [view setLayer: nil];
        expectClipping(view, YES, "layer = nil");
        [view release];

        view = newView([MaskingLayerView class]);
        [view setWantsLayer: YES];
        expectClipping(view, NO, "a layer from -makeBackingLayer gets the value of the view");
        [view release];

        NSScrollView *scrollView = (NSScrollView *) newView([NSScrollView class]);
        expectClipping(scrollView, NO, "a scroll view does not clip");
        expectClipping([scrollView contentView], YES, "its clip view does");
        [scrollView setWantsLayer: YES];
        expectClipping([scrollView contentView], YES, "also with a layer");
        [scrollView release];
        view = newView([NSClipView class]);
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject: view];
        expectClipping([NSKeyedUnarchiver unarchiveObjectWithData: data], YES, "a decoded clip view does");
        [view setClipsToBounds: NO];
        [view setWantsLayer: YES];
        expectClipping(view, NO, "a clip view that was told not to clip");
        [view release];

        // A sublayer that covers the view and more, in a view with round corners.
        view = newView([NSView class]);
        [view setWantsLayer: YES];
        [[view layer] setCornerRadius: 20];
        // On macOS 26.7.3 the radius alone makes a layer from AppKit clip.
        [view setClipsToBounds: NO];
        layer = [CALayer layer];
        [layer setFrame: CGRectMake(-10, -10, 60, 60)];
        CGColorRef color = CGColorCreateGenericRGB(0, 0, 1, 1);
        [layer setBackgroundColor: color];
        CGColorRelease(color);
        [[view layer] addSublayer: layer];
        unsigned outside, corner, middle;
        render(view, &outside, &corner, &middle);
        expect(outside == 255 && corner == 255 && middle == 255, "without clipping all is covered");
        [view setClipsToBounds: YES];
        render(view, &outside, &corner, &middle);
        expect(outside == 0 && corner == 0 && middle == 255, "with clipsToBounds = YES the corner is round");
        [view release];
    }
    printf(failures ? "FAILED %d\n" : "ALL PASSED\n", failures);
    return failures != 0;
}
