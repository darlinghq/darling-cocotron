// Guest regression test for custom CALayer display with an NSView delegate,
// allowsGroupBlending, needsLayoutOnGeometryChange and NSViewBackingLayer -context.
// The expectations follow black-box observation on macOS 10.14.4 and 26.7.3.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

@interface CALayer (TestPrivateContext)
- (id) context;
// private on macOS, so not in CALayer.h
@property BOOL allowsGroupBlending;
@property BOOL needsLayoutOnGeometryChange;
@end

static int failures = 0;

static void expect(BOOL condition, const char *what) {
    if (condition)
        return;
    fprintf(stderr, "FAIL: %s\n", what);
    failures++;
}


@interface PlainView : NSView {
@public
    int _drawRectCalls;
}
@end

@implementation PlainView
- (void) drawRect: (NSRect) rect { _drawRectCalls++; }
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

@interface CountingLayer : CALayer {
@public
    int _layoutCalls;
}
@end

@implementation CountingLayer
- (void) layoutSublayers { _layoutCalls++; }
@end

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

// NSView has no -displayLayer:, so a layer whose delegate is a view draws
// through its own -drawInContext: and not through the view.
static void testCustomLayerWithViewDelegateDraws(void) {
    PlainView *view = [[PlainView alloc] initWithFrame: NSMakeRect(0, 0, 32, 32)];
    expect(![view respondsToSelector: @selector(displayLayer:)],
           "NSView does not implement -displayLayer:");

    CustomDrawLayer *layer = [[CustomDrawLayer alloc] init];
    layer.bounds = CGRectMake(0, 0, 32, 32);
    layer.delegate = view;
    [layer setNeedsDisplay];
    [layer displayIfNeeded];
    expect(layer->_drawInContextCalls == 1, "custom layer -drawInContext: ran once via displayIfNeeded");
    expect(view->_drawRectCalls == 0, "custom layer display was not hijacked into NSView -drawRect:");
    expect(layer.contents != nil, "custom layer produced contents");
    layer.delegate = nil;
    [layer release];
    [view release];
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
}

static int layoutCallsAfter(CountingLayer *layer, void (^change)(CountingLayer *)) {
    [layer layoutIfNeeded];
    layer->_layoutCalls = 0;
    change(layer);
    [layer layoutIfNeeded];
    return layer->_layoutCalls;
}

// Black-box observation (macOS 10.14.4 and 26.7.3): the property is YES by default; while it is YES
// a change of the bounds, an origin-only one included, makes the layer lay out, and while it is NO
// no change does, a size change included. Position, anchorPoint, transform, sublayerTransform and
// zPosition never do.
static void testNeedsLayoutOnGeometryChange(void) {
    expect([[CALayer defaultValueForKey: @"needsLayoutOnGeometryChange"] isEqual: @YES],
           "needsLayoutOnGeometryChange defaultValueForKey is YES");

    CountingLayer *layer = [[CountingLayer alloc] init];
    layer.bounds = CGRectMake(0, 0, 20, 20);
    expect(layer.needsLayoutOnGeometryChange == YES, "needsLayoutOnGeometryChange defaults to YES");

    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.bounds = CGRectMake(0, 0, 23, 20); }) == 1,
           "size change lays out while the property is YES");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.bounds = CGRectMake(2, 3, 23, 20); }) == 1,
           "bounds origin change lays out while the property is YES");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.position = CGPointMake(10, 15); }) == 0,
           "position change does not lay out");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.anchorPoint = CGPointMake(0.25, 0.75); }) == 0,
           "anchorPoint change does not lay out");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.transform = CATransform3DMakeRotation(0.3, 0, 0, 1); }) == 0,
           "transform change does not lay out");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.sublayerTransform = CATransform3DMakeRotation(0.2, 0, 0, 1); }) == 0,
           "sublayerTransform change does not lay out");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.zPosition = 4; }) == 0,
           "zPosition change does not lay out");

    layer.needsLayoutOnGeometryChange = NO;
    expect(layer.needsLayoutOnGeometryChange == NO, "needsLayoutOnGeometryChange setter updates property");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.bounds = CGRectMake(2, 3, 30, 20); }) == 0,
           "size change does not lay out while the property is NO");
    expect(layoutCallsAfter(layer, ^(CountingLayer *l) { l.bounds = CGRectMake(5, 6, 30, 20); }) == 0,
           "bounds origin change does not lay out while the property is NO");

    CALayer *decoded = roundTripLayer(layer);
    expect(decoded != nil && decoded.needsLayoutOnGeometryChange == NO,
           "needsLayoutOnGeometryChange == NO survives keyed archiving");
    CALayer *decodedDefault = roundTripLayer([CALayer layer]);
    expect(decodedDefault != nil && decodedDefault.needsLayoutOnGeometryChange == YES,
           "needsLayoutOnGeometryChange default YES survives keyed archiving");
    [layer release];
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
        testCustomLayerWithViewDelegateDraws();
        testAllowsGroupBlending();
        testNeedsLayoutOnGeometryChange();
        testBackingLayerContext();
    }
    if (failures == 0)
        puts("PASS: quartzcore-custom-layer-display");
    return failures != 0 ? 1 : 0;
}
