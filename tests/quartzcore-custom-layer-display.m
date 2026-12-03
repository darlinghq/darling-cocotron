// Guest regression test for custom CALayer display, contentsAreFlipped with a
// flipped NSView delegate, allowsGroupBlending, needsLayoutOnGeometryChange,
// and NSViewBackingLayer -context.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

@interface CALayer (TestPrivateContext)
- (id) context;
@end

static int failures = 0;

static void expect(BOOL condition, const char *what) {
    if (condition)
        return;
    fprintf(stderr, "FAIL: %s\n", what);
    failures++;
}

@interface FlippedDelegateView : NSView {
@public
    BOOL _flipped;
    int _drawRectCalls;
}
@end

@implementation FlippedDelegateView
- (BOOL) isFlipped { return _flipped; }
- (void) drawRect: (NSRect) rect { _drawRectCalls++; }
@end

@interface DrawableDelegateView : FlippedDelegateView
@end

@implementation DrawableDelegateView
- (BOOL) canDraw { return YES; }
- (BOOL) isOpaque { return YES; }
@end

@interface CustomDrawLayer : CALayer {
@public
    int _drawInContextCalls;
}
@end

@implementation CustomDrawLayer
- (void) drawInContext: (CGContextRef) context {
    _drawInContextCalls++;
    CGContextSetRGBFillColor(context, 1, 0, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, self.bounds.size.width, 8));
}
@end

@interface DelegateDrawTarget : NSObject <CALayerDelegate> {
@public
    int _drawLayerCalls;
}
@end

@implementation DelegateDrawTarget
- (void) drawLayer: (CALayer *) layer inContext: (CGContextRef) context {
    _drawLayerCalls++;
    CGContextSetRGBFillColor(context, 0, 0, 1, 1);
    CGContextFillRect(context, CGRectMake(0, 0, layer.bounds.size.width, layer.bounds.size.height));
}
@end

@interface NonViewFlippedDelegate : NSObject
@end

@implementation NonViewFlippedDelegate
- (BOOL) isFlipped { return YES; }
@end

static BOOL imageRowIsRed(CGImageRef image, size_t row) {
    if (image == NULL || CFGetTypeID((CFTypeRef) image) != CGImageGetTypeID())
        return NO;
    if (row >= CGImageGetHeight(image) || CGImageGetWidth(image) == 0)
        return NO;
    CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(image));
    if (data == NULL)
        return NO;
    const uint32_t *pixel = (const uint32_t *) (CFDataGetBytePtr(data) + row * CGImageGetBytesPerRow(image));
    uint32_t p = pixel[0];
    BOOL red = (p >> 24) > 0xF0 && ((p >> 16) & 0xFF) > 0xF0 &&
               ((p >> 8) & 0xFF) < 0x10 && (p & 0xFF) < 0x10;
    CFRelease(data);
    return red;
}

static CGImageRef makeSolidGreenImage(size_t width, size_t height) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(
        NULL, width, height, 8, 0, space,
        kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);
    if (context == NULL)
        return NULL;
    CGContextSetRGBFillColor(context, 0, 1, 0, 1);
    CGContextFillRect(context, CGRectMake(0, 0, width, height));
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

static CALayer *roundTripLayer(CALayer *layer) {
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: layer
                                         requiringSecureCoding: YES
                                                         error: &error];
    if (data == nil)
        return nil;
    return [NSKeyedUnarchiver unarchivedObjectOfClass: [CALayer class]
                                             fromData: data
                                                error: &error];
}

static void testCustomLayerDisplayAndFlippedDelegate(void) {
    FlippedDelegateView *flippedView = [[FlippedDelegateView alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)];
    flippedView->_flipped = YES;
    expect(![flippedView respondsToSelector: @selector(displayLayer:)],
           "NSView must not implement -displayLayer:");

    CustomDrawLayer *flippedLayer = [[CustomDrawLayer alloc] init];
    flippedLayer.bounds = CGRectMake(0, 0, 32, 32);
    flippedLayer.delegate = flippedView;
    [flippedView setLayer: flippedLayer];
    [flippedView setWantsLayer: YES];

    expect([flippedLayer contentsAreFlipped],
           "custom CALayer with flipped NSView delegate has contentsAreFlipped == YES");

    [flippedView setNeedsDisplay: YES];
    expect([flippedLayer needsDisplay],
           "NSView -setNeedsDisplay: marks custom non-backing layer as needing display");

    [flippedLayer displayIfNeeded];
    expect(flippedLayer->_drawInContextCalls == 1,
           "custom CALayer -drawInContext: ran once via displayIfNeeded");
    expect(flippedView->_drawRectCalls == 0,
           "custom CALayer display was not hijacked into NSView -drawRect:");
    expect(flippedLayer.contents != nil,
           "custom CALayer produced bitmap contents");
    expect(imageRowIsRed((CGImageRef) flippedLayer.contents, 0) &&
           !imageRowIsRed((CGImageRef) flippedLayer.contents, 31),
           "flipped NSView delegate places y=0 strip at top row of contents");

    FlippedDelegateView *unflippedView = [[FlippedDelegateView alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)];
    unflippedView->_flipped = NO;
    CustomDrawLayer *unflippedLayer = [[CustomDrawLayer alloc] init];
    unflippedLayer.bounds = CGRectMake(0, 0, 32, 32);
    unflippedLayer.delegate = unflippedView;

    expect(![unflippedLayer contentsAreFlipped],
           "custom CALayer with unflipped NSView delegate has contentsAreFlipped == NO");
    [unflippedLayer display];
    expect(unflippedLayer->_drawInContextCalls == 1 && unflippedView->_drawRectCalls == 0,
           "unflipped custom CALayer draws via -drawInContext:");
    expect(imageRowIsRed((CGImageRef) unflippedLayer.contents, 31) &&
           !imageRowIsRed((CGImageRef) unflippedLayer.contents, 0),
           "unflipped NSView delegate places y=0 strip at bottom row of contents");

    // geometryFlipped + flipped NSView delegate remains flipped (not XORed to NO),
    // and non-NSView delegates with -isFlipped do not flip contentsAreFlipped.
    flippedLayer.geometryFlipped = YES;
    expect([flippedLayer contentsAreFlipped],
           "geometryFlipped == YES with flipped NSView delegate stays flipped");
    flippedLayer.geometryFlipped = NO;

    NonViewFlippedDelegate *nonView = [[NonViewFlippedDelegate alloc] init];
    CALayer *nonViewLayer = [CALayer layer];
    nonViewLayer.delegate = nonView;
    expect(![nonViewLayer contentsAreFlipped],
           "non-NSView delegate implementing -isFlipped does not flip contentsAreFlipped");
    nonViewLayer.delegate = nil;
    [nonView release];

    // -setNeedsDisplayInRect: only invalidates custom non-backing layer for non-empty visible rects,
    // both when the view starts clean and when it is already marked dirty.
    [flippedView setNeedsDisplay: NO];
    [flippedLayer displayIfNeeded];
    expect(![flippedLayer needsDisplay], "needsDisplay cleared before setNeedsDisplayInRect:");
    [flippedView setNeedsDisplayInRect: NSMakeRect(100, 100, 10, 10)];
    expect(![flippedLayer needsDisplay], "out-of-bounds setNeedsDisplayInRect: leaves needsDisplay NO");
    [flippedView setNeedsDisplayInRect: NSMakeRect(0, 0, 8, 8)];
    expect([flippedLayer needsDisplay], "in-bounds setNeedsDisplayInRect: marks custom layer dirty from clean view");
    [flippedLayer displayIfNeeded];
    [flippedView setNeedsDisplay: YES];
    [flippedLayer displayIfNeeded];
    [flippedView setNeedsDisplayInRect: NSMakeRect(100, 100, 10, 10)];
    expect(![flippedLayer needsDisplay], "out-of-bounds setNeedsDisplayInRect: on already-dirty view leaves needsDisplay NO");
    [flippedView setNeedsDisplayInRect: NSMakeRect(0, 0, 8, 8)];
    expect([flippedLayer needsDisplay], "in-bounds setNeedsDisplayInRect: on already-dirty view marks custom layer dirty");
    [flippedLayer displayIfNeeded];

    // View redraw (-display -> -drawRect:) also marks custom non-backing layer dirty.
    DrawableDelegateView *hostedView = [[DrawableDelegateView alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)];
    hostedView->_flipped = YES;
    CustomDrawLayer *hostedLayer = [[CustomDrawLayer alloc] init];
    hostedLayer.bounds = CGRectMake(0, 0, 32, 32);
    hostedLayer.delegate = hostedView;
    [hostedView setLayer: hostedLayer];
    [hostedView setWantsLayer: YES];
    [hostedView display];
    expect(hostedView->_drawRectCalls == 1 && [hostedLayer needsDisplay],
           "NSView -display (-drawRect:) marks custom non-backing layer as needing display");
    [hostedLayer displayIfNeeded];
    expect(hostedLayer->_drawInContextCalls == 1,
           "custom CALayer -drawInContext: runs after NSView -display");
    hostedLayer.delegate = nil;
    [hostedLayer release];
    [hostedView release];

    unflippedLayer.delegate = nil;
    flippedLayer.delegate = nil;
    [unflippedLayer release];
    [unflippedView release];
    [flippedLayer release];
    [flippedView release];
}

static void testPlainLayerKeepsExistingContents(void) {
    CGImageRef green = makeSolidGreenImage(16, 16);
    expect(green != NULL, "created green test image");

    CALayer *plain = [CALayer layer];
    plain.bounds = CGRectMake(0, 0, 16, 16);
    plain.contents = (id) green;
    [plain display];
    expect(plain.contents == (id) green, "plain CALayer -display preserves existing contents");

    NSView *hostView = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 16, 16)];
    plain.delegate = hostView;
    [plain setNeedsDisplay];
    [plain displayIfNeeded];
    expect(plain.contents == (id) green, "plain CALayer with NSView delegate preserves existing contents");
    plain.delegate = nil;
    [hostView release];

    DelegateDrawTarget *drawDelegate = [[DelegateDrawTarget alloc] init];
    CALayer *delegateDrawn = [CALayer layer];
    delegateDrawn.bounds = CGRectMake(0, 0, 16, 16);
    delegateDrawn.delegate = drawDelegate;
    [delegateDrawn display];
    expect(drawDelegate->_drawLayerCalls == 1 && delegateDrawn.contents != nil,
           "CALayer with -drawLayer:inContext: delegate still renders contents");
    delegateDrawn.delegate = nil;
    [drawDelegate release];

    CGImageRelease(green);
}

static void testAllowsGroupBlending(void) {
    expect([[CALayer defaultValueForKey: @"allowsGroupBlending"] isEqual: @YES],
           "allowsGroupBlending defaultValueForKey is YES");

    CALayer *layer = [CALayer layer];
    expect(layer.allowsGroupBlending == YES, "allowsGroupBlending defaults to YES");
    layer.allowsGroupBlending = NO;
    expect(layer.allowsGroupBlending == NO, "allowsGroupBlending round-trips NO");

    CALayer *decoded = roundTripLayer(layer);
    expect(decoded != nil && decoded.allowsGroupBlending == NO,
           "allowsGroupBlending == NO survives keyed archiving");

    CALayer *decodedDefault = roundTripLayer([CALayer layer]);
    expect(decodedDefault != nil && decodedDefault.allowsGroupBlending == YES,
           "allowsGroupBlending default YES survives keyed archiving");

    layer.allowsGroupBlending = YES;
    expect(layer.allowsGroupBlending == YES, "allowsGroupBlending round-trips YES");
}

static void testNeedsLayoutOnGeometryChange(void) {
    expect([[CALayer defaultValueForKey: @"needsLayoutOnGeometryChange"] isEqual: @NO],
           "needsLayoutOnGeometryChange defaultValueForKey is NO");

    CALayer *layer = [CALayer layer];
    expect(layer.needsLayoutOnGeometryChange == NO, "needsLayoutOnGeometryChange defaults to NO");
    layer.bounds = CGRectMake(0, 0, 20, 20);
    [layer layoutIfNeeded];
    expect(![layer needsLayout], "needsLayout cleared after layoutIfNeeded");

    // With needsLayoutOnGeometryChange == NO, only bounds size changes trigger layout.
    layer.position = CGPointMake(10, 15);
    layer.anchorPoint = CGPointMake(0, 0);
    layer.bounds = CGRectMake(2, 3, 20, 20);
    layer.transform = CATransform3DMakeTranslation(4, 5, 0);
    layer.sublayerTransform = CATransform3DMakeScale(2, 2, 1);
    expect(![layer needsLayout],
           "geometry changes do not set needsLayout when needsLayoutOnGeometryChange is NO");

    layer.needsLayoutOnGeometryChange = YES;
    expect(layer.needsLayoutOnGeometryChange == YES, "needsLayoutOnGeometryChange setter updates property");

    // Same-value writes must not spuriously trigger needsLayout.
    [layer layoutIfNeeded];
    layer.position = layer.position;
    layer.anchorPoint = layer.anchorPoint;
    layer.bounds = layer.bounds;
    layer.transform = layer.transform;
    layer.sublayerTransform = layer.sublayerTransform;
    expect(![layer needsLayout], "no-op geometry writes do not trigger needsLayout");

    // Actual changes on each geometry property trigger needsLayout.
    layer.position = CGPointMake(12, 18);
    expect([layer needsLayout], "position change triggers needsLayout");
    [layer layoutIfNeeded];

    layer.anchorPoint = CGPointMake(0.25, 0.75);
    expect([layer needsLayout], "anchorPoint change triggers needsLayout");
    [layer layoutIfNeeded];

    layer.bounds = CGRectMake(5, 6, 20, 20);
    expect([layer needsLayout], "bounds origin change triggers needsLayout");
    [layer layoutIfNeeded];

    layer.transform = CATransform3DIdentity;
    expect([layer needsLayout], "transform change triggers needsLayout");
    [layer layoutIfNeeded];

    layer.sublayerTransform = CATransform3DIdentity;
    expect([layer needsLayout], "sublayerTransform change triggers needsLayout");
    [layer layoutIfNeeded];

    layer.frame = CGRectMake(30, 40, 20, 20);
    expect([layer needsLayout], "frame origin change triggers needsLayout");

    CALayer *decoded = roundTripLayer(layer);
    expect(decoded != nil && decoded.needsLayoutOnGeometryChange == YES,
           "needsLayoutOnGeometryChange == YES survives keyed archiving");
}

static void testBackingLayerContext(void) {
    NSView *view = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 20, 20)];
    [view setWantsLayer: YES];
    CALayer *backing = [view layer];

    expect(backing != nil, "layer-backed NSView creates backing layer");
    expect([NSStringFromClass([backing class]) isEqualToString: @"NSViewBackingLayer"],
           "default backing layer is NSViewBackingLayer");
    expect([backing respondsToSelector: @selector(context)],
           "NSViewBackingLayer responds to -context directly");

    Method m = class_getInstanceMethod(object_getClass(backing), @selector(context));
    char *retType = m != NULL ? method_copyReturnType(m) : NULL;
    expect(retType != NULL && retType[0] == '@',
           "NSViewBackingLayer -context has object return type (not void stub)");
    free(retType);

    NSMethodSignature *sig = [backing methodSignatureForSelector: @selector(context)];
    expect(sig != nil && [sig methodReturnType][0] == '@',
           "NSViewBackingLayer methodSignatureForSelector:@selector(context) returns object type");

    id ctx = [backing context];
    expect(ctx == nil, "NSViewBackingLayer -context safely returns nil");
    [view release];
}

int main(void) {
    @autoreleasepool {
        testCustomLayerDisplayAndFlippedDelegate();
        testPlainLayerKeepsExistingContents();
        testAllowsGroupBlending();
        testNeedsLayoutOnGeometryChange();
        testBackingLayerContext();
    }
    if (failures == 0)
        puts("PASS: quartzcore-custom-layer-display");
    return failures != 0 ? 1 : 0;
}
