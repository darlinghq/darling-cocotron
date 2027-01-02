#include <pthread.h>
#import "CARetire.h"
#import <Foundation/NSAutoreleasePool.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <objc/runtime.h>
#import <QuartzCore/CAAnimation.h>
#import <QuartzCore/CAConstraintLayoutManager.h>
#import <QuartzCore/CALayer.h>
#import <QuartzCore/CALayerContext.h>
#import <QuartzCore/CAMediaTimingFunction.h>
#import <QuartzCore/CAScrollLayer.h>
#import <QuartzCore/CAShapeLayer.h>
#import <QuartzCore/CATransition.h>
#import <QuartzCore/CATextLayer.h>
#import <QuartzCore/CATransaction.h>
#import <IOSurface/IOSurface.h>
#import <Onyx2D/O2Image.h>
#import "CADynamicProperties.h"
#import "CAKeyedCoding.h"
#import <QuartzCore/CATransactionPrivate.h>
#import "CALayerInternal.h"
#import "CAAnimationInternal.h"
#import "CAPresentationModifier.h"

NSString *const kCAFilterLinear = @"linear";
NSString *const kCAFilterNearest = @"nearest";
NSString *const kCAFilterTrilinear = @"trilinear";
NSString *const kCAFilterBox = @"box";

NSString *const kCAGravityResizeAspect = @"resizeAspect";
NSString *const kCAGravityResizeAspectFill = @"resizeAspectFill";

NSString *const kCAGravityCenter = @"center";
NSString *const kCAGravityTop = @"top";
NSString *const kCAGravityBottom = @"bottom";
NSString *const kCAGravityLeft = @"left";
NSString *const kCAGravityRight = @"right";
NSString *const kCAGravityTopLeft = @"topLeft";
NSString *const kCAGravityTopRight = @"topRight";
NSString *const kCAGravityBottomLeft = @"bottomLeft";
NSString *const kCAGravityBottomRight = @"bottomRight";
NSString *const kCAGravityResize = @"resize";
CALayerCornerCurve const kCACornerCurveCircular = @"circular";
CALayerCornerCurve const kCACornerCurveContinuous = @"continuous";

NSString *const kCAOnOrderIn = @"onOrderIn";
NSString *const kCAOnOrderOut = @"onOrderOut";
NSString *const kCATransition = @"transition";

NSString *const kCAContentsFormatRGBA8Uint = @"RGBA8";
NSString *const kCAContentsFormatRGBA16Float = @"RGBAh";
NSString *const kCAContentsFormatGray8Uint = @"Gray8";
NSString *const kCAContentsFormatA8 = @"A8";
NSString *const kCAContentsFormatAutomatic = @"Automatic";

NSString *const kCAContentsScalingRepeat = @"repeat";
NSString *const kCAContentsScalingStretch = @"stretch";

NSString *const kCALayerContentsSwizzleAAAA = @"AAAA";
NSString *const kCALayerContentsSwizzleRGBA = @"RGBA";

NSString *const CADynamicRangeAutomatic = @"automatic";
NSString *const CADynamicRangeStandard = @"standard";
NSString *const CADynamicRangeConstrainedHigh = @"constrainedHigh";
NSString *const CADynamicRangeHigh = @"high";

NSString *const CAToneMapModeAutomatic = @"automatic";
NSString *const CAToneMapModeNever = @"never";
NSString *const CAToneMapModeIfSupported = @"ifSupported";

static char CALayerAnimationEntriesKey;
// An array of the running transition and the snapshot of the layer tree as it
// was when the transition was added.
static char CALayerTransitionKey;

@interface _CALayerAnimationEntry : NSObject {
@public
    CAAnimation *_animation;
    BOOL _didStart;
    BOOL _didStop;
    NSArray *_holds;
}
- (instancetype) initWithAnimation: (CAAnimation *) animation;
- (void) attachHolds: (NSArray *) holds;
- (void) invalidateHolds;
- (void) notifyDidStart;
- (void) notifyDidStopFinished: (BOOL) finished;
@end

@implementation _CALayerAnimationEntry

- (instancetype) initWithAnimation: (CAAnimation *) animation {
    if ((self = [super init]) != nil)
        _animation = [animation retain];
    return self;
}

- (void) dealloc {
    [self invalidateHolds];
    [_animation release];
    [super dealloc];
}

- (void) attachHolds: (NSArray *) holds {
    if ([holds count] == 0)
        return;
    NSArray *copy = [holds copy];
    NSArray *old = nil;
    @synchronized(self) {
        old = _holds;
        _holds = copy;
    }
    if (old != nil) {
        [CATransaction _invalidateAnimationHolds: old];
        [old release];
    }
}

- (void) invalidateHolds {
    NSArray *holds = nil;
    @synchronized(self) {
        holds = _holds;
        _holds = nil;
    }
    if (holds != nil) {
        [CATransaction _invalidateAnimationHolds: holds];
        [holds release];
    }
}

- (void) notifyDidStart {
    id<CAAnimationDelegate> delegate = [[_animation delegate] retain];
    if ([delegate respondsToSelector: @selector(animationDidStart:)])
        [delegate animationDidStart: _animation];
    [delegate release];
}

- (void) notifyDidStopFinished: (BOOL) finished {
    BOOL shouldNotify = NO;
    @synchronized(self) {
        if (!_didStop) {
            _didStop = YES;
            shouldNotify = YES;
        }
    }
    [self invalidateHolds];
    if (shouldNotify) {
        id<CAAnimationDelegate> delegate = [[_animation delegate] retain];
        if ([delegate respondsToSelector: @selector(animationDidStop:finished:)])
            [delegate animationDidStop: _animation finished: finished];
        [delegate release];
    }
}

@end

@implementation CALayer

static uint32_t nextShadowIdentity;

static uint32_t nextShadowLayerIdentity(void) {
    uint32_t value = __atomic_load_n(&nextShadowIdentity, __ATOMIC_RELAXED);

    while (value != UINT32_MAX) {
        uint32_t next = value + 1;
        if (__atomic_compare_exchange_n(&nextShadowIdentity, &value, next, YES,
                                        __ATOMIC_RELAXED, __ATOMIC_RELAXED))
            return next;
    }
    return 0;
}

static void advanceShadowGeneration(uint32_t *generation) {
    uint32_t value = __atomic_load_n(generation, __ATOMIC_RELAXED);

    while (value != 0) {
        uint32_t next = value == UINT32_MAX ? 0 : value + 1;
        if (__atomic_compare_exchange_n(generation, &value, next, YES,
                                        __ATOMIC_RELEASE, __ATOMIC_RELAXED))
            return;
    }
}

+ (instancetype) layer {
    return [[[self alloc] init] autorelease];
}

- (uint32_t) _shadowIdentity {
    return NS_EXTRA(CALayer, self)->_shadowIdentity;
}

- (uint32_t) _shadowGeneration {
    return __atomic_load_n(&NS_EXTRA(CALayer, self)->_shadowGeneration, __ATOMIC_ACQUIRE);
}

- (uint32_t) _shadowRootGeneration {
    return __atomic_load_n(&NS_EXTRA(CALayer, self)->_shadowRootGeneration, __ATOMIC_ACQUIRE);
}

- (void) _markShadowChanged {
    advanceShadowGeneration(&NS_EXTRA(CALayer, self)->_shadowGeneration);
    advanceShadowGeneration(&NS_EXTRA(CALayer, self)->_shadowRootGeneration);
}

- (void) _markShadowPlacementChanged {
    advanceShadowGeneration(&NS_EXTRA(CALayer, self)->_shadowGeneration);
}

- (BOOL) _canCacheRendererShadow {
    return [self class] == [CALayer class];
}

- (CALayerContext *) _context {
    return NS_EXTRA(CALayer, self)->_context;
}

- (void) _setContext: (CALayerContext *) context {
    CALayerContext *oldContext = NS_EXTRA(CALayer, self)->_context;
    if (oldContext != context) {
        // The snapshot points at the old context too.
        [self _discardTransitionSnapshot];
        [oldContext deleteTextureId: NS_EXTRA(CALayer, self)->_textureId];
        CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_textureId, nil);
    }

    NS_EXTRA(CALayer, self)->_context = context;
    if (context != nil)
        NS_EXTRA(CALayer, self)->_hasBeenCommitted = YES;
    if (oldContext != context) {
        NSArray *allEntries = nil;
        @synchronized(self) {
            NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
            allEntries = [[entries allValues] copy];
            if (context != nil) {
                for (_CALayerAnimationEntry *entry in allEntries) {
                    if (!entry->_didStop && entry->_holds == nil) {
                        NSArray *holds = [CATransaction _holdsForAnimation];
                        if (holds != nil)
                            [entry attachHolds: holds];
                    }
                }
            }
        }
        if (context == nil) {
            for (_CALayerAnimationEntry *entry in allEntries)
                [entry invalidateHolds];
        } else if ([allEntries count] > 0) {
            [self _startContextTimer];
        }
        [allEntries release];
    }
    [NS_EXTRA(CALayer, self)->_sublayers makeObjectsPerformSelector: @selector(_setContext:)
                                withObject: context];
    [NS_EXTRA(CALayer, self)->_mask _setContext: context];
}

unsigned long CALayerChangeStamp(CALayer *layer) {
    return __atomic_load_n(&NS_EXTRA(CALayer, layer)->_changeStamp, __ATOMIC_RELAXED);
}

static void markChanged(CALayer *self) {
    static unsigned long stamps;
    __atomic_store_n(&NS_EXTRA(CALayer, self)->_changeStamp, __atomic_add_fetch(&stamps, 1, __ATOMIC_RELAXED),
                     __ATOMIC_RELAXED);
}

// A layer is changed from whatever thread the app uses, but its _context is not retained: the
// context clears it while it is torn down, on the main thread. Another thread that read the
// pointer and then messaged it could reach a context that is being freed, and a perform it
// posted would retain one that is already beyond saving and run on the main thread later.
// So only the main thread messages the context. Another thread asks the layer, which its
// caller keeps alive and which the perform retains, to do it there; it looks at the pointer
// only to skip the hop for a layer that has no context.
- (void) _startContextTimer {
    markChanged(self);
    if (![NSThread isMainThread]) {
        if (NS_EXTRA(CALayer, self)->_context == nil)
            return;
        // One request at a time: a thread that changes layers fast would queue more than the main thread can handle.
        if (__atomic_exchange_n(&NS_EXTRA(CALayer, self)->_frameRequested, 1, __ATOMIC_ACQ_REL) != 0)
            return;
        [self performSelectorOnMainThread: @selector(_handleFrameRequest)
                               withObject: nil
                            waitUntilDone: NO
                                    modes: [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSRunLoopCommonModes,
                                             @"NSModalPanelRunLoopMode", nil]];
        return;
    }
    [NS_EXTRA(CALayer, self)->_context startTimerIfNeeded];
}

// The frame is drawn later on this thread, so it shows every change that found the request pending. A change after the
// exchange makes a new request.
- (void) _handleFrameRequest {
    __atomic_exchange_n(&NS_EXTRA(CALayer, self)->_frameRequested, 0, __ATOMIC_ACQ_REL);
    [NS_EXTRA(CALayer, self)->_context startTimerIfNeeded];
}

- (id) _contentsForRendering: (CGRect *) rect {
    CGRect bounds = NS_EXTRA(CALayer, self)->_bounds;
    CGRect extent = [self _contentsExtent];
    // The default extent is the bounds, which is what *rect holds already.
    if (!CGRectEqualToRect(extent, bounds) && !CGRectIsNull(extent))
        *rect = CGRectOffset(extent, -bounds.origin.x, -bounds.origin.y);
    return [self contents];
}

- (CGRect) _contentsExtent {
    return NS_EXTRA(CALayer, self)->_bounds;
}

- (void) _setVisibleRectHint: (CGRect) rect {
}

- (void) _takeAnimatedValuesOf: (CALayer *) model atTime: (CFTimeInterval) time {
}

- (CALayer *) superlayer {
    return NS_EXTRA(CALayer, self)->_superlayer;
}

// _sublayers is never nil, so the mutators can copy it; the public getter
// reports a layer without sublayers as nil, as macOS does.
- (NSArray *) sublayers {
    NSArray *sublayers = NS_EXTRA(CALayer, self)->_sublayers;
    return [sublayers count] > 0 ? sublayers : nil;
}

- (void) setSublayers: (NSArray *) sublayers {
    sublayers = sublayers != nil ? [sublayers copy] : [NSArray new];

    // The same layers in the same order change nothing.
    if ([sublayers isEqualToArray: NS_EXTRA(CALayer, self)->_sublayers]) {
        [sublayers release];
        return;
    }

    // A layer has a single superlayer, so the new sublayers leave the layers
    // they are in now.
    for (CALayer *layer in sublayers) {
        if (NS_EXTRA(CALayer, layer)->_superlayer != nil &&
            (NS_EXTRA(CALayer, layer)->_superlayer != self || layer == NS_EXTRA(CALayer, self)->_mask))
            [layer removeFromSuperlayer];
    }

    // Sublayers that are not kept stop pointing at this layer and its context
    // before the array that may own them goes away. Marks find them: a search
    // for each would make adding many sublayers one by one cubic.
    NSMutableArray *removed = nil;
    for (CALayer *layer in sublayers)
        NS_EXTRA(CALayer, layer)->_sublayerMark = YES;
    for (CALayer *layer in NS_EXTRA(CALayer, self)->_sublayers) {
        if (!NS_EXTRA(CALayer, layer)->_sublayerMark) {
            if (removed == nil)
                removed = [NSMutableArray new];
            [removed addObject: layer];
        }
    }
    for (CALayer *layer in sublayers)
        NS_EXTRA(CALayer, layer)->_sublayerMark = NO;
    for (CALayer *layer in removed) {
        [layer _setSuperLayer: nil];
        [layer _setContext: nil];
    }
    [removed release];

    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_sublayers, sublayers);
    // Setting the context goes through everything below a layer, so it is left
    // out for a layer that stays and has it.
    CALayerContext *context = NS_EXTRA(CALayer, self)->_context;
    NSMutableArray *changed = nil;
    for (CALayer *layer in sublayers) {
        if (NS_EXTRA(CALayer, layer)->_superlayer != self || NS_EXTRA(CALayer, layer)->_context != context) {
            [layer _setSuperLayer: self];
            if (changed == nil)
                changed = [NSMutableArray new];
            [changed addObject: layer];
        }
    }
    for (CALayer *layer in changed)
        [layer _setContext: context];
    [changed release];
    [self _markShadowChanged];
    [self _setNeedsLayoutForChange];
}

- (id<CALayerDelegate>) delegate {
    return NS_EXTRA(CALayer, self)->_delegate;
}

- (void) setDelegate: (id<CALayerDelegate>)value {
    if (NS_EXTRA(CALayer, self)->_delegate == value)
        return;
    NS_EXTRA(CALayer, self)->_delegate = value;
    [self _markShadowChanged];
}

- (NSString *) name {
    return NS_EXTRA(CALayer, self)->_name;
}

- (void) setName: (NSString *) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_name, value);
}

- (id<CALayoutManager>) layoutManager {
    return NS_EXTRA(CALayer, self)->_layoutManager;
}

- (void) setLayoutManager: (id<CALayoutManager>) value {
    [value retain];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_layoutManager, value);
    [self setNeedsLayout];
}

- (CGPoint) anchorPoint {
    return NS_EXTRA(CALayer, self)->_anchorPoint;
}

- (void) setAnchorPoint: (CGPoint) value {
    if (CGPointEqualToPoint(NS_EXTRA(CALayer, self)->_anchorPoint, value))
        return;
    NS_EXTRA(CALayer, self)->_anchorPoint = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CGPoint) position {
    return NS_EXTRA(CALayer, self)->_position;
}

// Asks for the action of a property that is about to change, as -setPosition:
// does, so that the implicit animation of a hosted layer (or the one its
// delegate answers with) starts from the value the property has now.
- (void) _requestImplicitActionForKey: (NSString *) key {
    CAAnimation *animation = [self animationForKey: key];

    [CATransaction _openImplicitTransactionIfNeeded];
    if (animation == nil && ![CATransaction disableActions]) {
        id<CAAction> action = [self actionForKey: key];

        [action runActionForKey: key object: self arguments: nil];
    }
}

- (void) setPosition: (CGPoint) value {
    // QUIRK: setting an animatable property to the value it has changes
    // nothing: the delegate and the layer's actions are not asked and no
    // implicit animation is added. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2): in a window-hosted layer tree,
    // position, bounds, opacity, cornerRadius, transform and hidden set to
    // their current values gave no -actionForLayer:forKey: call and no animation
    // key, while a different value gave one call and one animation key. On
    // macOS 10.14.4 (no window server, so no hosted tree and no animation
    // keys): same values gave no -actionForLayer:forKey: call, different
    // values gave one.
    // Test: tests/quartzcore-layer-idle-frames.m (same-value cases).
    if (CGPointEqualToPoint(NS_EXTRA(CALayer, self)->_position, value))
        return;

    CAAnimation *animation = [self animationForKey: @"position"];

    [CATransaction _openImplicitTransactionIfNeeded];
    if (animation == nil && ![CATransaction disableActions]) {
        id<CAAction> action = [self actionForKey: @"position"];

        [action runActionForKey: @"position" object: self arguments: nil];
    }

    NS_EXTRA(CALayer, self)->_position = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CGRect) bounds {
    return NS_EXTRA(CALayer, self)->_bounds;
}

- (void) setBounds: (CGRect) value {
    // QUIRK: as in -setPosition:, nothing happens for the value it has.
    if (CGRectEqualToRect(NS_EXTRA(CALayer, self)->_bounds, value))
        return;

    CAAnimation *animation = [self animationForKey: @"bounds"];

    [CATransaction _openImplicitTransactionIfNeeded];
    if (animation == nil && ![CATransaction disableActions]) {
        id<CAAction> action = [self actionForKey: @"bounds"];

        [action runActionForKey: @"bounds" object: self arguments: nil];
    }

    CGRect oldBounds = NS_EXTRA(CALayer, self)->_bounds;
    BOOL sizeChanged = !CGSizeEqualToSize(oldBounds.size, value.size);
    NS_EXTRA(CALayer, self)->_bounds = value;
    [self _markShadowChanged];
    [self _startContextTimer];
    // QUIRK: a change of the bounds (an origin-only one included) marks the layer as
    // needing layout when needsLayoutOnGeometryChange is YES (the default), and
    // not when it is NO, a size change included. Position, anchorPoint,
    // transform, sublayerTransform and zPosition never do. Not documented.
    // Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2),
    // counting -layoutSublayers calls after each change.
    // Test: tests/quartzcore-custom-layer-display.m (needsLayoutOnGeometryChange).
    if (NS_EXTRA(CALayer, self)->_needsLayoutOnGeometryChange)
        [self _setNeedsLayoutForChange];
    if (sizeChanged && NS_EXTRA(CALayer, self)->_needsDisplayOnBoundsChange)
        [self setNeedsDisplay];
    // Any change of the bounds rectangle, an origin-only one included, informs
    // the sublayers; the sublayers apply their autoresizing masks synchronously.
    if (!CGRectEqualToRect(oldBounds, value))
        [self resizeSublayersWithOldSize: oldBounds.size];
}

// SPI. GUESS: returns the layer's bounds size. Not documented; -size was
// observed via unrecognized-selector dispatch on a CALayer subclass; whether
// it lives on CALayer vs a category, reads bounds.size vs frame.size under a
// transform, or suppresses @dynamic size synthesis in subclasses has not been
// measured on real macOS yet.
// Test: tests/quartzcore-layer-size.m.
- (CGSize) size {
    return [self bounds].size;
}

// Splits the change of a superlayer's extent along one axis between the parts of
// a sublayer that its mask makes flexible. Returns the new origin and length.
static void CALayerAutoresizeAxis(CGFloat *origin, CGFloat *length, CGFloat delta, BOOL minMargin, BOOL sizable, BOOL maxMargin) {
    int margins = (minMargin ? 1 : 0) + (maxMargin ? 1 : 0);
    CGFloat sizeShare = 0, marginShare = 0;

    if (sizable) {
        // QUIRK: a flexible size takes a third of the change when a margin is
        // flexible too, and the flexible margins share the rest equally,
        // whatever the current sizes of the parts (unlike NSView's proportional
        // split). Not documented. Evidence: black-box observation on macOS 26.7.3
        // (tier 2). Test: tests/src/quartzcore_autoresizing.m (split cases).
        sizeShare = margins > 0 ? delta / 3 : delta;
        if (margins > 0)
            marginShare = (delta - sizeShare) / margins;
    } else if (margins > 0) {
        marginShare = delta / margins;
    }
    if (minMargin)
        *origin += marginShare;
    *length += sizeShare;
}

- (void) resizeSublayersWithOldSize: (CGSize) size {
    NSArray *children = [NS_EXTRA(CALayer, self)->_sublayers copy];

    for (CALayer *child in [children reverseObjectEnumerator])
        [child resizeWithOldSuperlayerSize: size];
    [children release];
}

- (void) resizeWithOldSuperlayerSize: (CGSize) size {
    CAAutoresizingMask mask = NS_EXTRA(CALayer, self)->_autoresizingMask;
    CALayer *superlayer = NS_EXTRA(CALayer, self)->_superlayer;

    if (mask == kCALayerNotSizable || superlayer == nil)
        return;

    CGSize newSize = [superlayer bounds].size;
    CGRect frame = [self frame];

    CALayerAutoresizeAxis(&frame.origin.x, &frame.size.width, newSize.width - size.width,
                          (mask & kCALayerMinXMargin) != 0, (mask & kCALayerWidthSizable) != 0, (mask & kCALayerMaxXMargin) != 0);
    CALayerAutoresizeAxis(&frame.origin.y, &frame.size.height, newSize.height - size.height,
                          (mask & kCALayerMinYMargin) != 0, (mask & kCALayerHeightSizable) != 0, (mask & kCALayerMaxYMargin) != 0);

    // QUIRK: the result is a whole-number rectangle: the origin rounds down and
    // the far edges round up, and a negative extent is flipped to a positive one.
    // Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/src/quartzcore_autoresizing.m (rounding cases).
    frame = CGRectStandardize(frame);
    CGFloat minX = floor(CGRectGetMinX(frame)), minY = floor(CGRectGetMinY(frame));
    CGFloat maxX = ceil(CGRectGetMaxX(frame)), maxY = ceil(CGRectGetMaxY(frame));
    frame = CGRectMake(minX, minY, maxX - minX, maxY - minY);

    if (!CGRectEqualToRect(frame, [self frame]))
        [self setFrame: frame];
}

// Maps a corner of the layer, given relative to the anchor point, through the
// layer's transform to the superlayer's coordinates; the 3D result is
// projected to the plane.
static CGPoint CALayerTransformedCorner(CATransform3D t, CGFloat x, CGFloat y, CGFloat z, CGPoint position) {
    CGFloat w = x * t.m14 + y * t.m24 + z * t.m34 + t.m44;
    CGFloat px = x * t.m11 + y * t.m21 + z * t.m31 + t.m41;
    CGFloat py = x * t.m12 + y * t.m22 + z * t.m32 + t.m42;

    if (w != 0 && w != 1) {
        px /= w;
        py /= w;
    }
    return CGPointMake(position.x + px, position.y + py);
}

// Whether a transform has no part in the third dimension or the perspective.
// Rotations built by CATransform3DMakeRotation leave rounding residue (float on
// 32-bit) in these entries, so they are compared with a tolerance.
static BOOL CALayerTransformIsAffine(CATransform3D t) {
    const CGFloat eps = 1e-6;

    return fabs(t.m13) < eps && fabs(t.m14) < eps && fabs(t.m23) < eps && fabs(t.m24) < eps &&
           fabs(t.m31) < eps && fabs(t.m32) < eps && fabs(t.m34) < eps && fabs(t.m43) < eps &&
           fabs(t.m33 - 1) < eps && fabs(t.m44 - 1) < eps;
}

- (CGRect) frame {
    CGRect bounds = NS_EXTRA(CALayer, self)->_bounds;
    CGPoint anchor = NS_EXTRA(CALayer, self)->_anchorPoint;
    CGPoint position = NS_EXTRA(CALayer, self)->_position;
    CATransform3D t = NS_EXTRA(CALayer, self)->_transform;
    CGRect result;

    if (CATransform3DIsIdentity(t)) {
        result.size = bounds.size;
        result.origin.x = position.x - result.size.width * anchor.x;
        result.origin.y = position.y - result.size.height * anchor.y;
        return result;
    }

    // The frame of a transformed layer is the bounding box of its transformed
    // bounds, in the superlayer's coordinates. The bounds origin does not take
    // part: the corners are the bounds size, relative to the anchor point.
    CGFloat z = -NS_EXTRA(CALayer, self)->_anchorPointZ;
    CGFloat left = -bounds.size.width * anchor.x, top = -bounds.size.height * anchor.y;
    CGPoint corners[4] = {
        CALayerTransformedCorner(t, left, top, z, position),
        CALayerTransformedCorner(t, left + bounds.size.width, top, z, position),
        CALayerTransformedCorner(t, left, top + bounds.size.height, z, position),
        CALayerTransformedCorner(t, left + bounds.size.width, top + bounds.size.height, z, position),
    };
    CGFloat minX = corners[0].x, maxX = corners[0].x, minY = corners[0].y, maxY = corners[0].y;

    for (int i = 1; i < 4; i++) {
        minX = MIN(minX, corners[i].x);
        maxX = MAX(maxX, corners[i].x);
        minY = MIN(minY, corners[i].y);
        maxY = MAX(maxY, corners[i].y);
    }
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

- (void) setFrame: (CGRect) value {
    CGPoint anchor = NS_EXTRA(CALayer, self)->_anchorPoint;
    CATransform3D t = NS_EXTRA(CALayer, self)->_transform;
    CGSize size = value.size;

    // QUIRK: with a transform, setting the frame is documented as undefined.
    // Observed: the bounds size becomes the frame size taken through the
    // inverse of the transform's 2x2 part, with the sign dropped, when the
    // transform is affine and invertible (a non-affine transform keeps the
    // frame size as is); the position is the frame origin plus the anchor
    // point's share of the frame size, less the transform's translation; the
    // bounds origin stays. The resulting frame is therefore not always the one that
    // was set (a rotation keeps its size but not its extent). Evidence:
    // black-box observation on macOS 26.7.3 (tier 2), probes in
    // vd-upstream/mac-probes/calayer-transformed-frame. A singular affine
    // transform was seen once (bounds width 0) and is left to keep the
    // bounds size here.
    // Test: tests/src/quartzcore_transformed_frame.m (setFrame cases).
    if (!CATransform3DIsIdentity(t)) {
        if (CALayerTransformIsAffine(t)) {
            CGFloat det = t.m11 * t.m22 - t.m12 * t.m21;

            if (det != 0) {
                size.width = fabs((value.size.width * t.m22 - value.size.height * t.m21) / det);
                size.height = fabs((value.size.height * t.m11 - value.size.width * t.m12) / det);
            } else {
                size = NS_EXTRA(CALayer, self)->_bounds.size;
            }
        }
    }

    CGPoint position;

    position.x = value.origin.x + value.size.width * anchor.x - t.m41;
    position.y = value.origin.y + value.size.height * anchor.y - t.m42;

    [self setPosition: position];

    CGRect bounds = NS_EXTRA(CALayer, self)->_bounds;

    bounds.size = size;

    [self setBounds: bounds];
}

- (float) opacity {
    return NS_EXTRA(CALayer, self)->_opacity;
}

- (void) setOpacity: (float) value {
    // QUIRK: as in -setPosition:, nothing happens for the value it has.
    if (NS_EXTRA(CALayer, self)->_opacity == value)
        return;

    CAAnimation *animation = [self animationForKey: @"opacity"];

    [CATransaction _openImplicitTransactionIfNeeded];
    if (animation == nil && ![CATransaction disableActions]) {
        id<CAAction> action = [self actionForKey: @"opacity"];

        [action runActionForKey: @"opacity" object: self arguments: nil];
    }

    NS_EXTRA(CALayer, self)->_opacity = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (BOOL) isOpaque {
    return NS_EXTRA(CALayer, self)->_opaque;
}

// SPI. Whether the layer's contents are known to be fully opaque, a hint kept apart from
// opaque. Observed on macOS 26.7.3: NO by default, independent of opaque in both directions,
// readable through key-value coding, and without an implicit action. Darling's renderer does
// not use the hint. Test: tests/quartzcore-contents-opaque.m.
- (BOOL) contentsOpaque {
    return NS_EXTRA(CALayer, self)->_contentsOpaque;
}

- (void) setContentsOpaque: (BOOL) value {
    NS_EXTRA(CALayer, self)->_contentsOpaque = value;
}

- (void) setOpaque: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_opaque == value)
        return;
    NS_EXTRA(CALayer, self)->_opaque = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

// Setting a property to the value it already has changes nothing on screen,
// so it must not ask for a frame.
static BOOL colorsEqual(CGColorRef a, CGColorRef b) {
    return a == b || (a != NULL && b != NULL && CGColorEqualToColor(a, b));
}

static BOOL valuesEqual(id a, id b) {
    return a == b || [a isEqual: b];
}

- (id) contents {
    return NS_EXTRA(CALayer, self)->_contents;
}

// Another thread may replace the contents at any time. What a frame reads stays until the frame has ended, so the caller
// gets its reference inside one.
- (id) _copyContents {
    const uint64_t frame = CAFrameBegin();
    id contents = [[self contents] retain];
    CAFrameEnd(frame);
    return contents;
}

#ifndef __ppc__ // no IOSurface on ppc (Mac OS X 10.6 API): contents are images
static BOOL isIOSurface(id value) {
    return value != nil && CFGetTypeID((CFTypeRef) value) == IOSurfaceGetTypeID();
}

// Whether setting the contents to value, which the layer already has, leaves
// what is drawn as it is. The renderer draws the same image object without
// uploading it again, and a surface whose pixels were not written to since
// they were last uploaded.
static BOOL contentsUnchanged(CALayer *layer, id value) {
    if (value != [layer contents])
        return NO;
    if (!isIOSurface(value))
        return YES;
    return [layer _textureContents] == value &&
           !CASurfaceChangedSince((IOSurfaceRef) value, [layer _textureSeed]);
}

// A layer that shows an IOSurface uses it, as the window server does on macOS, where
// IOSurfaceIsInUse is true for a surface that is on screen. A process that draws into a
// pool of surfaces and hands them to a layer (a software compositor) asks
// IOSurfaceIsInUse before it draws into one again; without the count it rewrites the
// surface the layer is still showing, and the layer displays the half-drawn frame.
static void useSurfaceContents(id contents) {
    if (isIOSurface(contents))
        IOSurfaceIncrementUseCount((IOSurfaceRef) contents);
}

static void unuseSurfaceContents(id contents) {
    if (isIOSurface(contents))
        IOSurfaceDecrementUseCount((IOSurfaceRef) contents);
}
#else
static BOOL contentsUnchanged(CALayer *layer, id value) {
    return value == [layer contents];
}

static void useSurfaceContents(id contents) {
}

static void unuseSurfaceContents(id contents) {
}
#endif /* __ppc__ */

- (void) setContents: (id) value {
    if (contentsUnchanged(self, value))
        return;
    NS_EXTRA(CALayer, self)->_reducedScale = 0;
    value = [value retain];
    useSurfaceContents(value);
    // Another thread may set the contents at the same time, so the old ones are taken out in one step: each value is
    // given up once. The new ones are in place before that, for a dealloc that comes back here.
    // Test: tests/quartzcore-layer-contents-threads.m
    id old = (id) __atomic_exchange_n((void **) &NS_EXTRA(CALayer, self)->_contents, (void *) value, __ATOMIC_ACQ_REL);
    unuseSurfaceContents(old);
    CARetireObject(old);
    [self _markShadowChanged];
    [self _startContextTimer];
}

// The layer's contents were changed in place (pixels written into the IOSurface or image it
// already shows): they are taken again at the next render, even if the surface's seed did not
// move, as setting new contents would.
- (void) setContentsChanged {
    [self _setTextureContents: nil];
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CGFloat) contentsScale {
    return NS_EXTRA(CALayer, self)->_contentsScale;
}

- (CGFloat) _pixelsPerPoint {
    if (NS_EXTRA(CALayer, self)->_reducedScale > 0)
        return NS_EXTRA(CALayer, self)->_reducedScale;
    return NS_EXTRA(CALayer, self)->_contentsScale > 0 ? NS_EXTRA(CALayer, self)->_contentsScale : 1;
}

- (void) setContentsScale: (CGFloat) value {
    if (NS_EXTRA(CALayer, self)->_contentsScale == value)
        return;
    NS_EXTRA(CALayer, self)->_contentsScale = value;
    [self _markShadowChanged];
    [self _startContextTimer];
    // What these layers show comes from their own properties, so they make it again. The contents of other
    // layers stay as they are until -setNeedsDisplay.
    if ([self _drawsOwnContent] || [self isKindOfClass: [CATextLayer class]])
        [self setNeedsDisplay];
}

- (CGRect) contentsCenter {
    return NS_EXTRA(CALayer, self)->_contentsCenter;
}

- (void) setContentsCenter: (CGRect) value {
    if (CGRectEqualToRect(NS_EXTRA(CALayer, self)->_contentsCenter, value))
        return;
    NS_EXTRA(CALayer, self)->_contentsCenter = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CALayerContentsFormat) contentsFormat {
    return NS_EXTRA(CALayer, self)->_contentsFormat;
}

- (void) setContentsFormat: (CALayerContentsFormat) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_contentsFormat, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_contentsFormat, value);
    [self _markShadowChanged];
}

- (CALayerContentsGravity) contentsGravity {
    return NS_EXTRA(CALayer, self)->_contentsGravity;
}

- (void) setContentsGravity: (CALayerContentsGravity) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_contentsGravity, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_contentsGravity, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CADynamicRange) preferredDynamicRange {
    return NS_EXTRA(CALayer, self)->_preferredDynamicRange;
}

- (void) setPreferredDynamicRange: (CADynamicRange) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_preferredDynamicRange, value);
}

- (CAToneMapMode) toneMapMode {
    return NS_EXTRA(CALayer, self)->_toneMapMode;
}

- (void) setToneMapMode: (CAToneMapMode) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_toneMapMode, value);
}

// Stored like the dynamic range: the renderer draws standard dynamic range only.
- (CGFloat) contentsHeadroom {
    return NS_EXTRA(CALayer, self)->_contentsHeadroom;
}

- (void) setContentsHeadroom: (CGFloat) value {
    NS_EXTRA(CALayer, self)->_contentsHeadroom = value;
}

- (BOOL) allowsEdgeAntialiasing {
    return NS_EXTRA(CALayer, self)->_allowsEdgeAntialiasing;
}

- (void) setAllowsEdgeAntialiasing: (BOOL) value {
    NS_EXTRA(CALayer, self)->_allowsEdgeAntialiasing = value;
}

- (CAEdgeAntialiasingMask) edgeAntialiasingMask {
    return NS_EXTRA(CALayer, self)->_edgeAntialiasingMask;
}

- (void) setEdgeAntialiasingMask: (CAEdgeAntialiasingMask) value {
    NS_EXTRA(CALayer, self)->_edgeAntialiasingMask = value;
}

- (CATransform3D) transform {
    return NS_EXTRA(CALayer, self)->_transform;
}

- (void) setTransform: (CATransform3D) value {
    if (CATransform3DEqualToTransform(NS_EXTRA(CALayer, self)->_transform, value))
        return;
    [self _requestImplicitActionForKey: @"transform"];
    NS_EXTRA(CALayer, self)->_transform = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CGAffineTransform) affineTransform {
    return CGAffineTransformMake(NS_EXTRA(CALayer, self)->_transform.m11, NS_EXTRA(CALayer, self)->_transform.m12,
                                 NS_EXTRA(CALayer, self)->_transform.m21, NS_EXTRA(CALayer, self)->_transform.m22,
                                 NS_EXTRA(CALayer, self)->_transform.m41, NS_EXTRA(CALayer, self)->_transform.m42);
}

- (void) setAffineTransform: (CGAffineTransform) value {
    [self setTransform: CATransform3DMakeAffineTransform(value)];
}

- (CATransform3D) sublayerTransform {
    return NS_EXTRA(CALayer, self)->_sublayerTransform;
}

- (void) setSublayerTransform: (CATransform3D) value {
    if (CATransform3DEqualToTransform(NS_EXTRA(CALayer, self)->_sublayerTransform, value))
        return;
    [self _requestImplicitActionForKey: @"sublayerTransform"];
    NS_EXTRA(CALayer, self)->_sublayerTransform = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (NSString *) minificationFilter {
    return NS_EXTRA(CALayer, self)->_minificationFilter;
}

- (void) setMinificationFilter: (NSString *) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_minificationFilter, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_minificationFilter, value);
    [self _markShadowChanged];
}

- (NSString *) magnificationFilter {
    return NS_EXTRA(CALayer, self)->_magnificationFilter;
}

- (void) setMagnificationFilter: (NSString *) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_magnificationFilter, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_magnificationFilter, value);
    [self _markShadowChanged];
}

static char CALayerUndefinedValuesKey;

// The values of the keys a layer has no property for and of the dynamic properties of its class
NSDictionary *_CALayerValues(CALayer *self) {
    return objc_getAssociatedObject(self, &CALayerUndefinedValuesKey);
}

// A frame on another thread may be reading the dictionary, so it is replaced and not changed.
static void replaceValues(CALayer *self, NSDictionary *added, NSString *removedKey) {
    NSDictionary *old;

    @synchronized(self) {
        old = [_CALayerValues(self) retain];
        NSMutableDictionary *values = old != nil ? [old mutableCopy] : [NSMutableDictionary new];
        if (added != nil)
            [values addEntriesFromDictionary: added];
        if (removedKey != nil)
            [values removeObjectForKey: removedKey];
        objc_setAssociatedObject(self, &CALayerUndefinedValuesKey, values, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [values release];
    }
    CARetireObject(old);
}

void _CALayerSetValue(CALayer *self, NSString *key, id value) {
    if (value != nil)
        replaceValues(self, [NSDictionary dictionaryWithObject: value forKey: key], nil);
    else if (_CALayerValues(self) != nil)
        replaceValues(self, nil, key);
}

// Shared by -init and -initWithLayer:. The latter must not call -init, or a
// subclass's override of -init would run again on the copy.
- (void) _setDefaults {
    NS_EXTRA(CALayer, self)->_shadowIdentity = nextShadowLayerIdentity();
    NS_EXTRA(CALayer, self)->_shadowGeneration = 1;
    NS_EXTRA(CALayer, self)->_shadowRootGeneration = 1;
    NS_EXTRA(CALayer, self)->_superlayer = nil;
    NS_EXTRA(CALayer, self)->_sublayers = [NSArray new];
    NS_EXTRA(CALayer, self)->_delegate = nil;
    NS_EXTRA(CALayer, self)->_anchorPoint = CGPointMake(0.5, 0.5);
    NS_EXTRA(CALayer, self)->_position = CGPointZero;
    NS_EXTRA(CALayer, self)->_bounds = CGRectZero;
    NS_EXTRA(CALayer, self)->_opacity = 1.0;
    NS_EXTRA(CALayer, self)->_opaque = NO;
    NS_EXTRA(CALayer, self)->_contents = nil;
    NS_EXTRA(CALayer, self)->_contentsScale = 1.0;
    // The whole contents image stretches, i.e. no fixed border.
    NS_EXTRA(CALayer, self)->_contentsCenter = CGRectMake(0, 0, 1, 1);
    NS_EXTRA(CALayer, self)->_contentsRect = CGRectMake(0, 0, 1, 1);
    NS_EXTRA(CALayer, self)->_doubleSided = YES;
    NS_EXTRA(CALayer, self)->_rasterizationScale = 1.0;
    NS_EXTRA(CALayer, self)->_contentsFormat = [kCAContentsFormatRGBA8Uint copy];
    NS_EXTRA(CALayer, self)->_contentsGravity = [kCAGravityResize copy];
    NS_EXTRA(CALayer, self)->_cornerCurve = [kCACornerCurveCircular copy];
    NS_EXTRA(CALayer, self)->_maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner |
                                              kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    NS_EXTRA(CALayer, self)->_allowsGroupOpacity = YES;
    NS_EXTRA(CALayer, self)->_allowsGroupBlending = YES;
    NS_EXTRA(CALayer, self)->_allowsDisplayCompositing = YES;
    NS_EXTRA(CALayer, self)->_needsLayoutOnGeometryChange = YES;
    NS_EXTRA(CALayer, self)->_disableUpdateMask = 0;
    NS_EXTRA(CALayer, self)->_allowsHitTesting = YES;
    NS_EXTRA(CALayer, self)->_shadowPathIsBounds = NO;
    NS_EXTRA(CALayer, self)->_hasBeenCommitted = NO;
    NS_EXTRA(CALayer, self)->_punchoutShadow = NO;
    NS_EXTRA(CALayer, self)->_layerMargin = CGSizeZero;
    NS_EXTRA(CALayer, self)->_shadowColor = CGColorCreateGenericRGB(0, 0, 0, 1);
    NS_EXTRA(CALayer, self)->_shadowOpacity = 0;
    NS_EXTRA(CALayer, self)->_shadowRadius = 3;
    NS_EXTRA(CALayer, self)->_shadowOffset = CGSizeMake(0, -3);
    NS_EXTRA(CALayer, self)->_preferredDynamicRange = [CADynamicRangeStandard copy];
    NS_EXTRA(CALayer, self)->_toneMapMode = [CAToneMapModeAutomatic copy];
    NS_EXTRA(CALayer, self)->_allowsEdgeAntialiasing = NO;
    NS_EXTRA(CALayer, self)->_edgeAntialiasingMask = kCALayerLeftEdge | kCALayerRightEdge | kCALayerBottomEdge | kCALayerTopEdge;
    NS_EXTRA(CALayer, self)->_transform = CATransform3DIdentity;
    NS_EXTRA(CALayer, self)->_sublayerTransform = CATransform3DIdentity;
    NS_EXTRA(CALayer, self)->_minificationFilter = kCAFilterLinear;
    NS_EXTRA(CALayer, self)->_magnificationFilter = kCAFilterLinear;
    NS_EXTRA(CALayer, self)->_animations = nil;
    NS_EXTRA(CALayer, self)->_hasAnimations = NO;
    NS_EXTRA(CALayer, self)->_speed = 1;
    NS_EXTRA(CALayer, self)->_fillMode = [kCAFillModeRemoved copy];
    // QUIRK: a new layer has contentsSwizzle "RGBA", contentsScaling "stretch" and a white
    // contentsMultiplyColor. These SPI properties are not documented. Evidence: black-box observation on
    // macOS 26.7.3 (tier 2). Test: tests/quartzcore-swiftui-layer-spis.m
    NS_EXTRA(CALayer, self)->_contentsSwizzle = [kCALayerContentsSwizzleRGBA copy];
    NS_EXTRA(CALayer, self)->_contentsScaling = [kCAContentsScalingStretch copy];
    NS_EXTRA(CALayer, self)->_contentsMultiplyColor = CGColorCreateGenericRGB(1, 1, 1, 1);
}

- init {
    [self _setDefaults];
    return self;
}

// A copy of a layer starts with the default state; the properties of the layer
// it is made from are not carried over, and the argument is not examined.
// Subclasses copy their own state in their overrides. The defaults are set
// without calling -init, so that a subclass's -init does not run again.
// QUIRK: macOS leaves the new layer in its default state, accepts any object
// (or nil) as the argument and does not raise. Not documented (the
// presentation layer copy is filled in by the system, not by this method).
// Evidence: black-box observation on macOS 26.7.3 (tier 2),
// vd-upstream mac-probes/v314-initwithlayer.m.
// Test: tests/quartzcore-layer-init-with-layer.swift
- initWithLayer: (id) layer {
    self = [super init];
    if (self != nil)
        [self _setDefaults];
    return self;
}

static char CALayerModelLayerKey;

// A plain layer that looks like this one does now, with copies of its sublayers.
- (CALayer *) _snapshotLayer {
    CALayer *copy = [CALayer layer];

    [copy setAnchorPoint: [self anchorPoint]];
    [copy setPosition: [self position]];
    [copy setBounds: [self bounds]];
    [copy setTransform: [self transform]];
    [copy setSublayerTransform: [self sublayerTransform]];
    [copy setOpacity: [self opacity]];
    [copy setHidden: [self isHidden]];
    [copy setZPosition: [self zPosition]];
    [copy setGeometryFlipped: [self isGeometryFlipped]];
    [copy setCornerRadius: [self cornerRadius]];
    [copy setCornerCurve: [self cornerCurve]];
    NS_EXTRA(CALayer, copy)->_wantsDynamicContentScaling = NS_EXTRA(CALayer, self)->_wantsDynamicContentScaling;
    [copy setMaskedCorners: [self maskedCorners]];
    [copy setBorderWidth: [self borderWidth]];
    [copy setBorderColor: [self borderColor]];
    [copy setBackgroundColor: [self backgroundColor]];
    [copy setShadowColor: [self shadowColor]];
    [copy setShadowOpacity: [self shadowOpacity]];
    [copy setShadowRadius: [self shadowRadius]];
    [copy setShadowOffset: [self shadowOffset]];
    [copy setShadowPath: [self shadowPath]];
    [copy setMasksToBounds: [self masksToBounds]];
    NS_EXTRA(CALayer, copy)->_isOwnSurface = NS_EXTRA(CALayer, self)->_isOwnSurface;
    [copy setContents: [self contents]];
    NS_EXTRA(CALayer, copy)->_reducedScale = NS_EXTRA(CALayer, self)->_reducedScale;
    [copy setContentsScale: [self contentsScale]];
    [copy setContentsGravity: [self contentsGravity]];
    [copy setContentsRect: [self contentsRect]];
    [copy setContentsCenter: [self contentsCenter]];

    for (CALayer *child in [self sublayers])
        [copy addSublayer: [child _snapshotLayer]];
    return copy;
}

- (void) _captureTransitionSnapshot: (CATransition *) transition {
    [self _discardTransitionSnapshot];

    [CATransaction begin];
    [CATransaction setDisableActions: YES];
    CALayer *snapshot;
    const uint64_t frame = CAFrameBegin(); // as in -presentationLayer
    @try {
        snapshot = [self _snapshotLayer];
    } @finally {
        CAFrameEnd(frame);
    }
    // Its layers need the context for their textures.
    [snapshot _setContext: NS_EXTRA(CALayer, self)->_context];
    [CATransaction commit];

    objc_setAssociatedObject(self, &CALayerTransitionKey,
                             [NSArray arrayWithObjects: transition, snapshot, nil],
                             OBJC_ASSOCIATION_RETAIN);
}

- (void) _discardTransitionSnapshot {
    NSArray *running = objc_getAssociatedObject(self, &CALayerTransitionKey);

    if (running != nil) {
        [(CALayer *) [running objectAtIndex: 1] _setContext: nil];
        objc_setAssociatedObject(self, &CALayerTransitionKey, nil, OBJC_ASSOCIATION_RETAIN);
    }
}

- (CALayer *) _transitionSnapshot: (CATransition **) transition {
    NSArray *running = objc_getAssociatedObject(self, &CALayerTransitionKey);

    if (running == nil)
        return nil;

    id animation = [running objectAtIndex: 0];

    for (NSString *key in [self animationKeys]) {
        if ([self animationForKey: key] == animation) {
            *transition = animation;
            return [running objectAtIndex: 1];
        }
    }
    [self _discardTransitionSnapshot];
    return nil;
}

// The layer as it appears now: a copy that has the values the running
// animations give. Its sublayers are not copied.
// GUESS: nil for a layer that was never part of a hosted tree and has no
// animations, standing for "not committed yet" in the documentation.
- (instancetype) presentationLayer {
    if (NS_EXTRA(CALayer, self)->_context == nil && ![self _hasAnyAnimations])
        return nil;

    // What the copy is given stays alive while other threads set new values.
    const uint64_t frame = CAFrameBegin();
    @try {
        return [self _makePresentationLayer];
    } @finally {
        CAFrameEnd(frame);
    }
}

- (instancetype) _makePresentationLayer {
    // It has these values before -initWithLayer: of a subclass runs, unlike other copies.
    CALayer *copy = [[self class] alloc];
    NSDictionary *values = _CALayerValues(self);
    if (values != nil)
        replaceValues(copy, values, nil);
    objc_setAssociatedObject(copy, &CALayerModelLayerKey, self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    copy = [[copy initWithLayer: self] autorelease];
    if (copy == nil)
        return nil;
    [copy setAnchorPoint: [self anchorPoint]];
    [copy setPosition: [self position]];
    [copy setBounds: [self bounds]];
    [copy setTransform: [self transform]];
    [copy setSublayerTransform: [self sublayerTransform]];
    [copy setOpacity: [self opacity]];
    [copy setHidden: [self isHidden]];
    [copy setZPosition: [self zPosition]];
    [copy setCornerRadius: [self cornerRadius]];
    [copy setBorderWidth: [self borderWidth]];
    [copy setBorderColor: [self borderColor]];
    [copy setBackgroundColor: [self backgroundColor]];
    [copy setShadowColor: [self shadowColor]];
    [copy setShadowOpacity: [self shadowOpacity]];
    [copy setShadowRadius: [self shadowRadius]];
    [copy setShadowOffset: [self shadowOffset]];
    [copy setShadowPath: [self shadowPath]];
    [copy setMasksToBounds: [self masksToBounds]];
    NS_EXTRA(CALayer, copy)->_isOwnSurface = NS_EXTRA(CALayer, self)->_isOwnSurface;
    [copy setContents: [self contents]];
    NS_EXTRA(CALayer, copy)->_reducedScale = NS_EXTRA(CALayer, self)->_reducedScale;
    [copy setContentsRect: [self contentsRect]];
    [copy setContentsCenter: [self contentsCenter]];
    [copy setContentsGravity: [self contentsGravity]];
    [copy setContentsScale: [self contentsScale]];
    [copy setGeometryFlipped: [self isGeometryFlipped]];
    [copy setName: [self name]];
    _CALayerApplyAnimations(self, copy,
                            [self convertTime: CACurrentMediaTime() fromLayer: nil]);

    // Set last: the delegate must not be asked for actions of the copy, and
    // the pointers are not retained.
    NS_EXTRA(CALayer, copy)->_delegate = NS_EXTRA(CALayer, self)->_delegate;
    NS_EXTRA(CALayer, copy)->_superlayer = NS_EXTRA(CALayer, self)->_superlayer;
    return copy;
}

- (BOOL) _isPresentationCopyOf: (id) layer {
    return layer != nil && objc_getAssociatedObject(self, &CALayerModelLayerKey) == layer;
}

- (instancetype) modelLayer {
    return objc_getAssociatedObject(self, &CALayerModelLayerKey) ?: self;
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

static BOOL isOpaqueBlack(CGColorRef color) {
    if (color == NULL || CGColorGetNumberOfComponents(color) != 4)
        return NO;
    const CGFloat *c = CGColorGetComponents(color);
    return c[0] == 0 && c[1] == 0 && c[2] == 0 && c[3] == 1;
}

// A layer archive holds the layer's own state: the delegate, the superlayer,
// animations and the render context are left out; the parent restores the
// superlayer when it decodes its sublayers. Properties at their default value
// are not written (macOS writes some that were set explicitly to a default
// value; that is not tracked here), except the four that always are.
// Subclasses add their keys by overriding -_encodeAttributes:.
- (void) encodeWithCoder: (NSCoder *) coder {
    CAArchiveWriter *writer = [CAArchiveWriter writerWithCoder: coder];
    [writer setLayer: self];
    [self _encodeAttributes: writer];
    [writer finish];
}

- (void) _encodeAttributes: (CAArchiveWriter *) w {
    [w encodeBool: NS_EXTRA(CALayer, self)->_allowsEdgeAntialiasing forKey: @"allowsEdgeAntialiasing"];
    [w encodeBool: NS_EXTRA(CALayer, self)->_allowsGroupOpacity forKey: @"allowsGroupOpacity"];
    [w encodeObject: NS_EXTRA(CALayer, self)->_contentsFormat forKey: @"contentsFormat"];
    [w encodeObject: NS_EXTRA(CALayer, self)->_cornerCurve forKey: @"cornerCurve"];
    if (NS_EXTRA(CALayer, self)->_wantsDynamicContentScaling)
        [w encodeBool: YES forKey: @"wantsDynamicContentScaling"];

    if ([NS_EXTRA(CALayer, self)->_sublayers count] > 0)
        [w encodeArray: NS_EXTRA(CALayer, self)->_sublayers forKey: @"sublayers"];
    if (NS_EXTRA(CALayer, self)->_mask != nil)
        [w encodeObject: NS_EXTRA(CALayer, self)->_mask forKey: @"mask"];
    if (NS_EXTRA(CALayer, self)->_name != nil)
        [w encodeObject: NS_EXTRA(CALayer, self)->_name forKey: @"name"];
    if (NS_EXTRA(CALayer, self)->_anchorPoint.x != 0.5 || NS_EXTRA(CALayer, self)->_anchorPoint.y != 0.5)
        [w encodePoint: NS_EXTRA(CALayer, self)->_anchorPoint forKey: @"anchorPoint"];
    if (NS_EXTRA(CALayer, self)->_anchorPointZ != 0)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_anchorPointZ forKey: @"anchorPointZ"];
    if (NS_EXTRA(CALayer, self)->_position.x != 0 || NS_EXTRA(CALayer, self)->_position.y != 0)
        [w encodePoint: NS_EXTRA(CALayer, self)->_position forKey: @"position"];
    if (NS_EXTRA(CALayer, self)->_zPosition != 0)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_zPosition forKey: @"zPosition"];
    if (!CGRectEqualToRect(NS_EXTRA(CALayer, self)->_bounds, CGRectZero))
        [w encodeRect: NS_EXTRA(CALayer, self)->_bounds forKey: @"bounds"];
    if (NS_EXTRA(CALayer, self)->_opacity != 1)
        [w encodeFloat: NS_EXTRA(CALayer, self)->_opacity forKey: @"opacity"];
    if (NS_EXTRA(CALayer, self)->_opaque)
        [w encodeBool: YES forKey: @"opaque"];
    if (NS_EXTRA(CALayer, self)->_contents != nil)
        [w encodeContents: NS_EXTRA(CALayer, self)->_contents forKey: @"contents"];
    if (NS_EXTRA(CALayer, self)->_contentsScale != 1)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_contentsScale forKey: @"contentsScale"];
    if (!CGRectEqualToRect(NS_EXTRA(CALayer, self)->_contentsCenter, CGRectMake(0, 0, 1, 1)))
        [w encodeRect: NS_EXTRA(CALayer, self)->_contentsCenter forKey: @"contentsCenter"];
    if (!CGRectEqualToRect(NS_EXTRA(CALayer, self)->_contentsRect, CGRectMake(0, 0, 1, 1)))
        [w encodeRect: NS_EXTRA(CALayer, self)->_contentsRect forKey: @"contentsRect"];
    if (![NS_EXTRA(CALayer, self)->_contentsGravity isEqualToString: kCAGravityResize])
        [w encodeObject: NS_EXTRA(CALayer, self)->_contentsGravity forKey: @"contentsGravity"];
    if (NS_EXTRA(CALayer, self)->_shadowPath != NULL)
        [w encodePath: NS_EXTRA(CALayer, self)->_shadowPath forKey: @"shadowPath"];
    if (NS_EXTRA(CALayer, self)->_edgeAntialiasingMask != (kCALayerLeftEdge | kCALayerRightEdge | kCALayerBottomEdge | kCALayerTopEdge))
        [w encodeInt: NS_EXTRA(CALayer, self)->_edgeAntialiasingMask forKey: @"edgeAntialiasingMask"];
    if (NS_EXTRA(CALayer, self)->_autoresizingMask != 0)
        [w encodeInt: NS_EXTRA(CALayer, self)->_autoresizingMask forKey: @"autoresizingMask"];
    if (!CATransform3DIsIdentity(NS_EXTRA(CALayer, self)->_transform))
        [w encodeTransform: NS_EXTRA(CALayer, self)->_transform forKey: @"transform"];
    if (!CATransform3DIsIdentity(NS_EXTRA(CALayer, self)->_sublayerTransform))
        [w encodeTransform: NS_EXTRA(CALayer, self)->_sublayerTransform forKey: @"sublayerTransform"];
    if (![NS_EXTRA(CALayer, self)->_minificationFilter isEqualToString: kCAFilterLinear])
        [w encodeObject: NS_EXTRA(CALayer, self)->_minificationFilter forKey: @"minificationFilter"];
    if (![NS_EXTRA(CALayer, self)->_magnificationFilter isEqualToString: kCAFilterLinear])
        [w encodeObject: NS_EXTRA(CALayer, self)->_magnificationFilter forKey: @"magnificationFilter"];
    if (NS_EXTRA(CALayer, self)->_minificationFilterBias != 0)
        [w encodeFloat: NS_EXTRA(CALayer, self)->_minificationFilterBias forKey: @"minificationFilterBias"];
    if (NS_EXTRA(CALayer, self)->_backgroundColor != NULL)
        [w encodeColor: NS_EXTRA(CALayer, self)->_backgroundColor forKey: @"backgroundColor"];
    if (NS_EXTRA(CALayer, self)->_borderColor != NULL && !isOpaqueBlack(NS_EXTRA(CALayer, self)->_borderColor))
        [w encodeColor: NS_EXTRA(CALayer, self)->_borderColor forKey: @"borderColor"];
    if (NS_EXTRA(CALayer, self)->_borderWidth != 0)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_borderWidth forKey: @"borderWidth"];
    if (NS_EXTRA(CALayer, self)->_cornerRadius != 0)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_cornerRadius forKey: @"cornerRadius"];
    if (NS_EXTRA(CALayer, self)->_masksToBounds)
        [w encodeBool: YES forKey: @"masksToBounds"];
    if (NS_EXTRA(CALayer, self)->_filters != nil)
        [w encodeArray: NS_EXTRA(CALayer, self)->_filters forKey: @"filters"];
    if (NS_EXTRA(CALayer, self)->_backgroundFilters != nil)
        [w encodeArray: NS_EXTRA(CALayer, self)->_backgroundFilters forKey: @"backgroundFilters"];
    if (NS_EXTRA(CALayer, self)->_compositingFilter != nil)
        [w encodeObject: NS_EXTRA(CALayer, self)->_compositingFilter forKey: @"compositingFilter"];
    if (NS_EXTRA(CALayer, self)->_shadowColor != NULL && !isOpaqueBlack(NS_EXTRA(CALayer, self)->_shadowColor))
        [w encodeColor: NS_EXTRA(CALayer, self)->_shadowColor forKey: @"shadowColor"];
    if (NS_EXTRA(CALayer, self)->_shadowOpacity != 0)
        [w encodeFloat: NS_EXTRA(CALayer, self)->_shadowOpacity forKey: @"shadowOpacity"];
    if (NS_EXTRA(CALayer, self)->_shadowRadius != 3)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_shadowRadius forKey: @"shadowRadius"];
    if (NS_EXTRA(CALayer, self)->_shadowOffset.width != 0 || NS_EXTRA(CALayer, self)->_shadowOffset.height != -3)
        [w encodeSize: NS_EXTRA(CALayer, self)->_shadowOffset forKey: @"shadowOffset"];
    if (NS_EXTRA(CALayer, self)->_hidden)
        [w encodeBool: YES forKey: @"hidden"];
    if (NS_EXTRA(CALayer, self)->_geometryFlipped)
        [w encodeBool: YES forKey: @"geometryFlipped"];
    if (!NS_EXTRA(CALayer, self)->_doubleSided)
        [w encodeBool: NO forKey: @"doubleSided"];
    if (NS_EXTRA(CALayer, self)->_shouldRasterize)
        [w encodeBool: YES forKey: @"shouldRasterize"];
    if (NS_EXTRA(CALayer, self)->_rasterizationScale != 1)
        [w encodeDouble: NS_EXTRA(CALayer, self)->_rasterizationScale forKey: @"rasterizationScale"];
    if (NS_EXTRA(CALayer, self)->_drawsAsynchronously)
        [w encodeBool: YES forKey: @"drawsAsynchronously"];
    if (!NS_EXTRA(CALayer, self)->_allowsGroupBlending)
        [w encodeBool: NO forKey: @"allowsGroupBlending"];
    if (!NS_EXTRA(CALayer, self)->_allowsDisplayCompositing)
        [w encodeBool: NO forKey: @"allowsDisplayCompositing"];
    if (NS_EXTRA(CALayer, self)->_needsDisplayOnBoundsChange)
        [w encodeBool: YES forKey: @"needsDisplayOnBoundsChange"];
    if (!NS_EXTRA(CALayer, self)->_needsLayoutOnGeometryChange)
        [w encodeBool: NO forKey: @"needsLayoutOnGeometryChange"];
    if (NS_EXTRA(CALayer, self)->_disableUpdateMask != 0)
        [w encodeUnsignedInt: NS_EXTRA(CALayer, self)->_disableUpdateMask forKey: @"disableUpdateMask"];
    if (!NS_EXTRA(CALayer, self)->_allowsHitTesting)
        [w encodeBool: NO forKey: @"allowsHitTesting"];
    if (NS_EXTRA(CALayer, self)->_shadowPathIsBounds)
        [w encodeBool: YES forKey: @"shadowPathIsBounds"];
    if (NS_EXTRA(CALayer, self)->_punchoutShadow)
        [w encodeBool: YES forKey: @"punchoutShadow"];
    if (NS_EXTRA(CALayer, self)->_constraints != nil)
        [w encodeArray: NS_EXTRA(CALayer, self)->_constraints forKey: @"constraints"];
    if (NS_EXTRA(CALayer, self)->_layoutManager != nil)
        [w encodeObject: NS_EXTRA(CALayer, self)->_layoutManager forKey: @"layoutManager"];
    if (NS_EXTRA(CALayer, self)->_actions != nil)
        [w encodeObject: NS_EXTRA(CALayer, self)->_actions forKey: @"actions"];
    if (NS_EXTRA(CALayer, self)->_style != nil)
        [w encodeObject: NS_EXTRA(CALayer, self)->_style forKey: @"style"];
    [self _encodeDynamicProperties: w];
}

- initWithCoder: (NSCoder *) coder {
    CAArchiveReader *reader = [CAArchiveReader readerWithCoder: coder];
    self = [super init];
    if (self == nil)
        return nil;
    [self _setDefaults];
    [self _decodeAttributes: reader];
    return self;
}

// Keys that are absent keep their defaults. Scalars are assigned directly, since
// some setters start implicit animations or notify the context.
- (void) _decodeAttributes: (CAArchiveReader *) r {
    BOOL flag;
    int integer;
    float single;
    double real;
    CGPoint point;
    CGSize size;
    CGRect rect;
    CATransform3D transform;

    if ([r decodeBool: &flag forKey: @"allowsEdgeAntialiasing"])
        NS_EXTRA(CALayer, self)->_allowsEdgeAntialiasing = flag;
    if ([r decodeBool: &flag forKey: @"allowsGroupOpacity"])
        NS_EXTRA(CALayer, self)->_allowsGroupOpacity = flag;
    NSString *string = [r decodeStringForKey: @"contentsFormat"];
    if (string != nil)
        [self setContentsFormat: string];
    string = [r decodeStringForKey: @"cornerCurve"];
    if (string != nil)
        [self setCornerCurve: string];
    string = [r decodeStringForKey: @"contentsGravity"];
    if (string != nil)
        [self setContentsGravity: string];
    string = [r decodeStringForKey: @"minificationFilter"];
    if (string != nil)
        [self setMinificationFilter: string];
    string = [r decodeStringForKey: @"magnificationFilter"];
    if (string != nil)
        [self setMagnificationFilter: string];
    string = [r decodeStringForKey: @"name"];
    if (string != nil)
        [self setName: string];
    id compositingFilter = [r decodeObjectOfClasses: [NSSet setWithObjects: [NSString class], nil]
                                             forKey: @"compositingFilter"];
    if (compositingFilter != nil)
        [self setCompositingFilter: compositingFilter];

    if ([r decodePoint: &point forKey: @"anchorPoint"])
        NS_EXTRA(CALayer, self)->_anchorPoint = point;
    if ([r decodePoint: &point forKey: @"position"])
        NS_EXTRA(CALayer, self)->_position = point;
    if ([r decodeDouble: &real forKey: @"anchorPointZ"])
        NS_EXTRA(CALayer, self)->_anchorPointZ = real;
    if ([r decodeDouble: &real forKey: @"zPosition"])
        NS_EXTRA(CALayer, self)->_zPosition = real;
    if ([r decodeRect: &rect forKey: @"bounds"])
        NS_EXTRA(CALayer, self)->_bounds = rect;
    if ([r decodeFloat: &single forKey: @"opacity"])
        NS_EXTRA(CALayer, self)->_opacity = single;
    if ([r decodeBool: &flag forKey: @"wantsDynamicContentScaling"])
        NS_EXTRA(CALayer, self)->_wantsDynamicContentScaling = flag;
    if ([r decodeBool: &flag forKey: @"opaque"])
        NS_EXTRA(CALayer, self)->_opaque = flag;
    if ([r decodeDouble: &real forKey: @"contentsScale"])
        NS_EXTRA(CALayer, self)->_contentsScale = real;
    if ([r decodeRect: &rect forKey: @"contentsCenter"])
        NS_EXTRA(CALayer, self)->_contentsCenter = rect;
    if ([r decodeRect: &rect forKey: @"contentsRect"])
        NS_EXTRA(CALayer, self)->_contentsRect = rect;
    if ([r decodeInt: &integer forKey: @"edgeAntialiasingMask"])
        NS_EXTRA(CALayer, self)->_edgeAntialiasingMask = integer;
    if ([r decodeInt: &integer forKey: @"autoresizingMask"])
        NS_EXTRA(CALayer, self)->_autoresizingMask = integer;
    if ([r decodeTransform: &transform forKey: @"transform"])
        NS_EXTRA(CALayer, self)->_transform = transform;
    if ([r decodeTransform: &transform forKey: @"sublayerTransform"])
        NS_EXTRA(CALayer, self)->_sublayerTransform = transform;
    if ([r decodeFloat: &single forKey: @"minificationFilterBias"])
        NS_EXTRA(CALayer, self)->_minificationFilterBias = single;
    if ([r decodeDouble: &real forKey: @"borderWidth"])
        NS_EXTRA(CALayer, self)->_borderWidth = real;
    if ([r decodeDouble: &real forKey: @"cornerRadius"])
        NS_EXTRA(CALayer, self)->_cornerRadius = real;
    if ([r decodeBool: &flag forKey: @"masksToBounds"])
        NS_EXTRA(CALayer, self)->_masksToBounds = flag;
    if ([r decodeFloat: &single forKey: @"shadowOpacity"])
        NS_EXTRA(CALayer, self)->_shadowOpacity = single;
    if ([r decodeDouble: &real forKey: @"shadowRadius"])
        NS_EXTRA(CALayer, self)->_shadowRadius = real;
    if ([r decodeSize: &size forKey: @"shadowOffset"])
        NS_EXTRA(CALayer, self)->_shadowOffset = size;
    if ([r decodeBool: &flag forKey: @"hidden"])
        NS_EXTRA(CALayer, self)->_hidden = flag;
    if ([r decodeBool: &flag forKey: @"geometryFlipped"])
        NS_EXTRA(CALayer, self)->_geometryFlipped = flag;
    if ([r decodeBool: &flag forKey: @"doubleSided"])
        NS_EXTRA(CALayer, self)->_doubleSided = flag;
    if ([r decodeBool: &flag forKey: @"shouldRasterize"])
        NS_EXTRA(CALayer, self)->_shouldRasterize = flag;
    if ([r decodeDouble: &real forKey: @"rasterizationScale"])
        NS_EXTRA(CALayer, self)->_rasterizationScale = real;
    if ([r decodeBool: &flag forKey: @"drawsAsynchronously"])
        NS_EXTRA(CALayer, self)->_drawsAsynchronously = flag;
    if ([r decodeBool: &flag forKey: @"allowsGroupBlending"])
        NS_EXTRA(CALayer, self)->_allowsGroupBlending = flag;
    if ([r decodeBool: &flag forKey: @"allowsDisplayCompositing"])
        NS_EXTRA(CALayer, self)->_allowsDisplayCompositing = flag;
    if ([r decodeBool: &flag forKey: @"needsDisplayOnBoundsChange"])
        NS_EXTRA(CALayer, self)->_needsDisplayOnBoundsChange = flag;
    if ([r decodeBool: &flag forKey: @"needsLayoutOnGeometryChange"])
        NS_EXTRA(CALayer, self)->_needsLayoutOnGeometryChange = flag;
    unsigned int uinteger = 0;
    if ([r decodeUnsignedInt: &uinteger forKey: @"disableUpdateMask"])
        NS_EXTRA(CALayer, self)->_disableUpdateMask = (uint32_t) uinteger;
    if ([r decodeBool: &flag forKey: @"allowsHitTesting"])
        NS_EXTRA(CALayer, self)->_allowsHitTesting = flag;
    if ([r decodeBool: &flag forKey: @"shadowPathIsBounds"])
        NS_EXTRA(CALayer, self)->_shadowPathIsBounds = flag;
    if ([r decodeBool: &flag forKey: @"punchoutShadow"])
        NS_EXTRA(CALayer, self)->_punchoutShadow = flag;

    // The copies below have no context yet, so the setters only retain or copy.
    CGColorRef color = [r copyColorForKey: @"backgroundColor"];
    if (color != NULL) {
        [self setBackgroundColor: color];
        CGColorRelease(color);
    }
    color = [r copyColorForKey: @"borderColor"];
    if (color != NULL) {
        [self setBorderColor: color];
        CGColorRelease(color);
    }
    color = [r copyColorForKey: @"shadowColor"];
    if (color != NULL) {
        [self setShadowColor: color];
        CGColorRelease(color);
    }
    CGPathRef path = [r copyPathForKey: @"shadowPath"];
    if (path != NULL) {
        [self setShadowPath: path];
        CGPathRelease(path);
    }
    id contents = [r copyContentsForKey: @"contents"];
    if (contents != nil) {
        [self setContents: contents];
        [contents release];
    }

    NSArray *array = [r decodeArrayForKey: @"filters"];
    if (array != nil)
        [self setFilters: array];
    array = [r decodeArrayForKey: @"backgroundFilters"];
    if (array != nil)
        [self setBackgroundFilters: array];
    array = [r decodeArrayForKey: @"constraints"];
    if (array != nil)
        [self setConstraints: array];
    // Any class may be a layout manager, so the archive names it; it must
    // conform to CALayoutManager and be a coding class of ours or the application's.
    id layoutManager = [r decodeObjectOfClasses: [NSSet setWithObjects: [CAConstraintLayoutManager class], nil]
                                         forKey: @"layoutManager"];
    if (layoutManager != nil)
        [self setLayoutManager: layoutManager];
    NSDictionary *dictionary = [r decodeObjectOfClasses: [NSSet setWithObjects: [NSDictionary class], [NSString class],
                                                                                [NSNumber class], [NSNull class], nil]
                                                 forKey: @"actions"];
    if ([dictionary isKindOfClass: [NSDictionary class]])
        [self setActions: dictionary];
    dictionary = [r decodeObjectOfClasses: [NSSet setWithObjects: [NSDictionary class], [NSString class],
                                                                  [NSNumber class], [NSNull class], nil]
                                   forKey: @"style"];
    if ([dictionary isKindOfClass: [NSDictionary class]])
        [self setStyle: dictionary];

    CALayer *mask = [r decodeObjectOfClasses: [NSSet setWithObject: [CALayer class]] forKey: @"mask"];
    if (mask != nil)
        [self setMask: mask];
    array = [r decodeArrayForKey: @"sublayers"];
    if (array != nil)
        [self setSublayers: array];
    [self _decodeDynamicProperties: r];
}

- (void) dealloc {
    [self _discardTransitionSnapshot];
    for (CALayer *layer in NS_EXTRA(CALayer, self)->_sublayers)
        NS_EXTRA(CALayer, layer)->_superlayer = nil;
    [NS_EXTRA(CALayer, self)->_sublayers release];
    [NS_EXTRA(CALayer, self)->_name release];
    [NS_EXTRA(CALayer, self)->_fillMode release];
    [NS_EXTRA(CALayer, self)->_layoutManager release];
    [NS_EXTRA(CALayer, self)->_constraints release];
    NSArray *allEntries = nil;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        allEntries = [[entries allValues] copy];
        [entries removeAllObjects];
    }
    for (_CALayerAnimationEntry *entry in allEntries)
        [entry invalidateHolds];
    [allEntries release];
    [NS_EXTRA(CALayer, self)->_animations release];
    [NS_EXTRA(CALayer, self)->_animationKeys release];
    [NS_EXTRA(CALayer, self)->_minificationFilter release];
    [NS_EXTRA(CALayer, self)->_magnificationFilter release];
    [NS_EXTRA(CALayer, self)->_contentsFormat release];
    [NS_EXTRA(CALayer, self)->_contentsGravity release];
    [NS_EXTRA(CALayer, self)->_cornerCurve release];
    if (NS_EXTRA(CALayer, self)->_shadowPath)
        CGPathRelease(NS_EXTRA(CALayer, self)->_shadowPath);
    if ([NS_EXTRA(CALayer, self)->_mask superlayer] == self)
        [NS_EXTRA(CALayer, self)->_mask _setSuperLayer: nil];
    [NS_EXTRA(CALayer, self)->_mask release];
    [NS_EXTRA(CALayer, self)->_filters release];
    [NS_EXTRA(CALayer, self)->_compositingFilter release];
    [NS_EXTRA(CALayer, self)->_backgroundFilters release];
    [NS_EXTRA(CALayer, self)->_actions release];
    [NS_EXTRA(CALayer, self)->_style release];
    if (NS_EXTRA(CALayer, self)->_shadowColor)
        CGColorRelease(NS_EXTRA(CALayer, self)->_shadowColor);
    [NS_EXTRA(CALayer, self)->_preferredDynamicRange release];
    [NS_EXTRA(CALayer, self)->_toneMapMode release];
    if (NS_EXTRA(CALayer, self)->_backgroundColor)
        CGColorRelease(NS_EXTRA(CALayer, self)->_backgroundColor);
    if (NS_EXTRA(CALayer, self)->_borderColor)
        CGColorRelease(NS_EXTRA(CALayer, self)->_borderColor);
    id contents = NS_EXTRA(CALayer, self)->_contents;
    NS_EXTRA(CALayer, self)->_contents = nil;
    unuseSurfaceContents(contents);
    [contents release];
    [NS_EXTRA(CALayer, self)->_textureContents release];
    [NS_EXTRA(CALayer, self)->_contentsSwizzle release];
    [NS_EXTRA(CALayer, self)->_contentsScaling release];
    if (NS_EXTRA(CALayer, self)->_contentsMultiplyColor)
        CGColorRelease(NS_EXTRA(CALayer, self)->_contentsMultiplyColor);
    [NS_EXTRA(CALayer, self)->_presentationModifiers release];
    NS_EXTRA_FREE(CALayer, self);
    [super dealloc];
}

static void replaceColor(CGColorRef *slot, CGColorRef value) {
    if (*slot == value)
        return;
    if (value)
        CGColorRetain(value);
    CAReplaceCFObject((const void **) slot, value);
}

- (CGColorRef) backgroundColor {
    return NS_EXTRA(CALayer, self)->_backgroundColor;
}

// Appearance changes need a new frame even when no view is redisplayed: the
// context's timer renders and presents one, then stops again once idle.
- (void) setBackgroundColor: (CGColorRef) value {
    if (colorsEqual(NS_EXTRA(CALayer, self)->_backgroundColor, value))
        return;
    [self _requestImplicitActionForKey: @"backgroundColor"];
    replaceColor(&NS_EXTRA(CALayer, self)->_backgroundColor, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CGColorRef) borderColor {
    return NS_EXTRA(CALayer, self)->_borderColor;
}

- (void) setBorderColor: (CGColorRef) value {
    if (colorsEqual(NS_EXTRA(CALayer, self)->_borderColor, value))
        return;
    [self _requestImplicitActionForKey: @"borderColor"];
    replaceColor(&NS_EXTRA(CALayer, self)->_borderColor, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CGFloat) borderWidth {
    return NS_EXTRA(CALayer, self)->_borderWidth;
}

- (void) setBorderWidth: (CGFloat) value {
    if (NS_EXTRA(CALayer, self)->_borderWidth == value)
        return;
    [self _requestImplicitActionForKey: @"borderWidth"];
    NS_EXTRA(CALayer, self)->_borderWidth = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CGFloat) cornerRadius {
    return NS_EXTRA(CALayer, self)->_cornerRadius;
}

- (void) setCornerRadius: (CGFloat) value {
    if (NS_EXTRA(CALayer, self)->_cornerRadius == value)
        return;
    [self _requestImplicitActionForKey: @"cornerRadius"];
    NS_EXTRA(CALayer, self)->_cornerRadius = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

// Dynamic content scaling needs a display-list backing store. Keep the
// request for callers while drawing with the existing contents scale.
NS_EXTRA_SYNTHESIZE_ASSIGN(CALayer, wantsDynamicContentScaling, _wantsDynamicContentScaling, BOOL, wantsDynamicContentScaling, setWantsDynamicContentScaling:)

// QUIRK: 1.528665 for the continuous curve. Only documented as a factor to multiply the radius with. Evidence: black-box
// observation on macOS 26.7.3 and 27.3 (tier 2). Test: test_quirk_corner_curve_factor in tests/appkit-controls-properties.m
+ (CGFloat) cornerCurveExpansionFactor: (CALayerCornerCurve) curve {
    return [curve isEqualToString: kCACornerCurveContinuous] ? CAContinuousCornerExtent : 1;
}

- (CALayerCornerCurve) cornerCurve {
    return NS_EXTRA(CALayer, self)->_cornerCurve;
}

- (void) setCornerCurve: (CALayerCornerCurve) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_cornerCurve, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_cornerCurve, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CACornerMask) maskedCorners {
    return NS_EXTRA(CALayer, self)->_maskedCorners;
}

- (void) setMaskedCorners: (CACornerMask) value {
    if (NS_EXTRA(CALayer, self)->_maskedCorners == value)
        return;
    NS_EXTRA(CALayer, self)->_maskedCorners = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) masksToBounds {
    return NS_EXTRA(CALayer, self)->_masksToBounds;
}

- (void) setMasksToBounds: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_masksToBounds == value)
        return;
    NS_EXTRA(CALayer, self)->_masksToBounds = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (void) _setOwnSurface: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_isOwnSurface == value)
        return;
    NS_EXTRA(CALayer, self)->_isOwnSurface = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) _clipsContents {
    return [self masksToBounds] || NS_EXTRA(CALayer, self)->_isOwnSurface;
}

- (CGFloat) _renderedCornerRadius {
    // The corners of a sheet's window on macOS 26.7.3, measured from a picture
    // of the window of our own Mac Catalyst program: a continuous curve that
    // cuts off as much as a circle of this radius, in screen points.
    static const CGFloat windowCornerRadius = 27;
    CGFloat radius = [self cornerRadius];

    if (radius <= 0 && NS_EXTRA(CALayer, self)->_isOwnSurface)
        return windowCornerRadius;
    return radius;
}

- (CALayer *) mask {
    return NS_EXTRA(CALayer, self)->_mask;
}

- (void) setMask: (CALayer *) value {
    if (value == NS_EXTRA(CALayer, self)->_mask)
        return;
    if (value == self)
        [NSException raise: NSInvalidArgumentException
                    format: @"A layer cannot mask itself"];
    // The layer is the superlayer of its mask (macOS 26.7.3), which is not among its sublayers. A layer has one place in a
    // tree, so a new mask leaves its old one.
    // Test: tests/quartzcore-layer-mask.m
    [value retain];
    if ([value superlayer] != nil)
        [value removeFromSuperlayer];
    [value _setSuperLayer: self];
    [value _setContext: NS_EXTRA(CALayer, self)->_context];
    // In one step, as in -setContents:: from here on another thread may take the new mask out and give it up.
    // Test: tests/quartzcore-layer-contents-threads.m
    CALayer *old = (CALayer *) __atomic_exchange_n((void **) &NS_EXTRA(CALayer, self)->_mask, (void *) value,
                                                   __ATOMIC_ACQ_REL);
    // Two threads may set the same mask: it stays then, and only the second reference to it is given up.
    if (old != value) {
        [old _setContext: nil];
        [old _setSuperLayer: nil];
    }
    CARetireObject(old);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (NSArray *) filters {
    return NS_EXTRA(CALayer, self)->_filters;
}

- (void) setFilters: (NSArray *) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_filters, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_filters, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (id) compositingFilter {
    return NS_EXTRA(CALayer, self)->_compositingFilter;
}

- (void) setCompositingFilter: (id) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_compositingFilter, value))
        return;
    [value retain];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_compositingFilter, value);
    [self _startContextTimer];
}

- (CGColorRef) shadowColor {
    return NS_EXTRA(CALayer, self)->_shadowColor;
}

- (void) setShadowColor: (CGColorRef) value {
    if (colorsEqual(NS_EXTRA(CALayer, self)->_shadowColor, value))
        return;
    [self _requestImplicitActionForKey: @"shadowColor"];
    replaceColor(&NS_EXTRA(CALayer, self)->_shadowColor, value);
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (float) shadowOpacity {
    return NS_EXTRA(CALayer, self)->_shadowOpacity;
}

- (void) setShadowOpacity: (float) value {
    if (NS_EXTRA(CALayer, self)->_shadowOpacity == value)
        return;
    [self _requestImplicitActionForKey: @"shadowOpacity"];
    NS_EXTRA(CALayer, self)->_shadowOpacity = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CGFloat) shadowRadius {
    return NS_EXTRA(CALayer, self)->_shadowRadius;
}

- (void) setShadowRadius: (CGFloat) value {
    if (NS_EXTRA(CALayer, self)->_shadowRadius == value)
        return;
    [self _requestImplicitActionForKey: @"shadowRadius"];
    NS_EXTRA(CALayer, self)->_shadowRadius = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (CGSize) shadowOffset {
    return NS_EXTRA(CALayer, self)->_shadowOffset;
}

- (void) setShadowOffset: (CGSize) value {
    if (CGSizeEqualToSize(NS_EXTRA(CALayer, self)->_shadowOffset, value))
        return;
    [self _requestImplicitActionForKey: @"shadowOffset"];
    NS_EXTRA(CALayer, self)->_shadowOffset = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CGPathRef) shadowPath {
    return NS_EXTRA(CALayer, self)->_shadowPath;
}

- (void) setShadowPath: (CGPathRef) value {
    if (NS_EXTRA(CALayer, self)->_shadowPath == value)
        return;
    CGPathRef copy = value ? CGPathCreateCopy(value) : NULL;
    CAReplaceCFObject((const void **) &NS_EXTRA(CALayer, self)->_shadowPath, copy);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) allowsGroupOpacity {
    return NS_EXTRA(CALayer, self)->_allowsGroupOpacity;
}

- (void) setAllowsGroupOpacity: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_allowsGroupOpacity == value)
        return;
    NS_EXTRA(CALayer, self)->_allowsGroupOpacity = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) allowsGroupBlending {
    return NS_EXTRA(CALayer, self)->_allowsGroupBlending;
}

- (void) setAllowsGroupBlending: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_allowsGroupBlending == value)
        return;
    NS_EXTRA(CALayer, self)->_allowsGroupBlending = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) allowsDisplayCompositing {
    return NS_EXTRA(CALayer, self)->_allowsDisplayCompositing;
}

- (void) setAllowsDisplayCompositing: (BOOL) value {
    BOOL normalized = value ? YES : NO;
    if (NS_EXTRA(CALayer, self)->_allowsDisplayCompositing == normalized)
        return;
    NS_EXTRA(CALayer, self)->_allowsDisplayCompositing = normalized;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (uint32_t) disableUpdateMask {
    return NS_EXTRA(CALayer, self)->_disableUpdateMask;
}

- (void) setDisableUpdateMask: (uint32_t) mask {
    if (NS_EXTRA(CALayer, self)->_disableUpdateMask == mask)
        return;
    NS_EXTRA(CALayer, self)->_disableUpdateMask = mask;
    [self _startContextTimer];
}

- (BOOL) allowsHitTesting {
    return NS_EXTRA(CALayer, self)->_allowsHitTesting;
}

- (void) setAllowsHitTesting: (BOOL) value {
    BOOL normalized = value ? YES : NO;
    if (NS_EXTRA(CALayer, self)->_allowsHitTesting == normalized)
        return;
    NS_EXTRA(CALayer, self)->_allowsHitTesting = normalized;
    [self _startContextTimer];
}

- (BOOL) shadowPathIsBounds {
    return NS_EXTRA(CALayer, self)->_shadowPathIsBounds;
}

- (void) setShadowPathIsBounds: (BOOL) value {
    BOOL normalized = value ? YES : NO;
    if (NS_EXTRA(CALayer, self)->_shadowPathIsBounds == normalized)
        return;
    NS_EXTRA(CALayer, self)->_shadowPathIsBounds = normalized;
    [self _startContextTimer];
}

- (BOOL) punchoutShadow {
    return NS_EXTRA(CALayer, self)->_punchoutShadow;
}

- (void) setPunchoutShadow: (BOOL) value {
    BOOL normalized = value ? YES : NO;
    if (NS_EXTRA(CALayer, self)->_punchoutShadow == normalized)
        return;
    NS_EXTRA(CALayer, self)->_punchoutShadow = normalized;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) hasBeenCommitted {
    return NS_EXTRA(CALayer, self)->_hasBeenCommitted;
}

// SPI. GUESS: store-only margin geometry on CALayer (CGSizeZero by default,
// storing width and height without layout or implicit-animation side effects).
// Not documented; -setMargin: was observed via unrecognized-selector dispatch
// on a CATextLayer subclass; the CGSize type, getter, default value, KVC and
// layout effects have not been measured on real macOS yet.
// Test: tests/quartzcore-layer-margin.m.
- (CGSize) margin {
    return NS_EXTRA(CALayer, self)->_layerMargin;
}

- (void) setMargin: (CGSize) value {
    NS_EXTRA(CALayer, self)->_layerMargin = value;
}

- (BOOL) isHidden {
    return NS_EXTRA(CALayer, self)->_hidden;
}

- (void) setHidden: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_hidden == value)
        return;
    NS_EXTRA(CALayer, self)->_hidden = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CAAutoresizingMask) autoresizingMask {
    return NS_EXTRA(CALayer, self)->_autoresizingMask;
}

- (void) setAutoresizingMask: (CAAutoresizingMask) value {
    NS_EXTRA(CALayer, self)->_autoresizingMask = value;
}

- (CGFloat) zPosition {
    return NS_EXTRA(CALayer, self)->_zPosition;
}

- (void) setZPosition: (CGFloat) value {
    if (NS_EXTRA(CALayer, self)->_zPosition == value)
        return;
    [self _requestImplicitActionForKey: @"zPosition"];
    NS_EXTRA(CALayer, self)->_zPosition = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CGFloat) anchorPointZ {
    return NS_EXTRA(CALayer, self)->_anchorPointZ;
}

- (void) setAnchorPointZ: (CGFloat) value {
    if (NS_EXTRA(CALayer, self)->_anchorPointZ == value)
        return;
    NS_EXTRA(CALayer, self)->_anchorPointZ = value;
    [self _markShadowPlacementChanged];
    [self _startContextTimer];
}

- (CGRect) contentsRect {
    return NS_EXTRA(CALayer, self)->_contentsRect;
}

- (void) setContentsRect: (CGRect) value {
    if (CGRectEqualToRect(NS_EXTRA(CALayer, self)->_contentsRect, value))
        return;
    NS_EXTRA(CALayer, self)->_contentsRect = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (float) minificationFilterBias {
    return NS_EXTRA(CALayer, self)->_minificationFilterBias;
}

- (void) setMinificationFilterBias: (float) value {
    if (NS_EXTRA(CALayer, self)->_minificationFilterBias == value)
        return;
    NS_EXTRA(CALayer, self)->_minificationFilterBias = value;
    [self _markShadowChanged];
}

- (NSArray *) backgroundFilters {
    return NS_EXTRA(CALayer, self)->_backgroundFilters;
}

- (void) setBackgroundFilters: (NSArray *) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_backgroundFilters, value);
    [self _startContextTimer];
}

- (BOOL) isDoubleSided {
    return NS_EXTRA(CALayer, self)->_doubleSided;
}

- (void) setDoubleSided: (BOOL) value {
    NS_EXTRA(CALayer, self)->_doubleSided = value;
}

- (BOOL) shouldRasterize {
    return NS_EXTRA(CALayer, self)->_shouldRasterize;
}

- (void) setShouldRasterize: (BOOL) value {
    NS_EXTRA(CALayer, self)->_shouldRasterize = value;
}

- (CGFloat) rasterizationScale {
    return NS_EXTRA(CALayer, self)->_rasterizationScale;
}

- (void) setRasterizationScale: (CGFloat) value {
    NS_EXTRA(CALayer, self)->_rasterizationScale = value;
}

- (BOOL) drawsAsynchronously {
    return NS_EXTRA(CALayer, self)->_drawsAsynchronously;
}

- (void) setDrawsAsynchronously: (BOOL) value {
    NS_EXTRA(CALayer, self)->_drawsAsynchronously = value;
}

- (NSDictionary *) actions {
    return NS_EXTRA(CALayer, self)->_actions;
}

- (void) setActions: (NSDictionary *) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_actions, value);
}

- (NSDictionary *) style {
    return NS_EXTRA(CALayer, self)->_style;
}

- (void) setStyle: (NSDictionary *) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_style, value);
}

- (void) _setSuperLayer: (CALayer *) parent {
    NS_EXTRA(CALayer, self)->_superlayer = parent;
}

- (void) _removeSublayer: (CALayer *) child {
    if (child == NS_EXTRA(CALayer, self)->_mask) {
        // The caller still uses it, and this layer may be its only owner.
        [[child retain] autorelease];
        [self setMask: nil];
        return;
    }
    NSMutableArray *layers = [NS_EXTRA(CALayer, self)->_sublayers mutableCopy];
    [layers removeObjectIdenticalTo: child];
    [self setSublayers: layers];
    [layers release];
}

- (void) addSublayer: (CALayer *) layer {
    [self insertSublayer: layer atIndex: (unsigned int)[NS_EXTRA(CALayer, self)->_sublayers count]];
}

- (void) insertSublayer: (CALayer *) layer atIndex: (unsigned int) index {
    if (layer == nil) {
        [NSException raise: NSInvalidArgumentException
                    format: @"Cannot insert a nil sublayer"];
    }
    if (index > [NS_EXTRA(CALayer, self)->_sublayers count]) {
        [NSException raise: NSRangeException
                    format: @"Sublayer index %u exceeds count %lu", index,
                            (unsigned long)[NS_EXTRA(CALayer, self)->_sublayers count]];
    }
    for (CALayer *ancestor = self; ancestor != nil; ancestor = [ancestor superlayer]) {
        if (ancestor == layer) {
            [NSException raise: NSInvalidArgumentException
                        format: @"Cannot insert a layer into itself or its descendant"];
        }
    }

    // Keep the child alive if its old parent is its only owner. Removing it
    // first also prevents duplicate entries when this is an in-parent move.
    [layer retain];
    NSMutableArray *layers = [NS_EXTRA(CALayer, self)->_sublayers mutableCopy];
    if ([layer superlayer] == self) {
        NSUInteger oldIndex = [layers indexOfObjectIdenticalTo: layer];
        if (oldIndex != NSNotFound) {
            [layers removeObjectAtIndex: oldIndex];
            if (oldIndex < index)
                index--;
        }
    } else if ([layer superlayer] != nil) {
        [layer removeFromSuperlayer];
    }

    if (index > [layers count])
        index = (unsigned int)[layers count];
    [layers insertObject: layer atIndex: index];
    [self setSublayers: layers];
    [layers release];
    [layer release];
    [self _startContextTimer];
}

- (void) insertSublayer: (CALayer *) layer below: (CALayer *) sibling {
    [self _insertSublayer: layer nextTo: sibling above: NO];
}

- (void) insertSublayer: (CALayer *) layer above: (CALayer *) sibling {
    [self _insertSublayer: layer nextTo: sibling above: YES];
}

- (void) _insertSublayer: (CALayer *) layer
                  nextTo: (CALayer *) sibling
                   above: (BOOL) above
{
    if (layer == sibling)
        return;

    // Take the layer out first, so that the sibling's index is the one it
    // has once the layer is no longer in the array.
    [layer retain];
    if (layer != nil && [layer superlayer] == self)
        [layer removeFromSuperlayer];

    NSUInteger index = [NS_EXTRA(CALayer, self)->_sublayers indexOfObjectIdenticalTo: sibling];
    if (index == NSNotFound) {
        [layer autorelease];
        [NSException raise: NSInvalidArgumentException
                    format: @"The sibling layer is not a sublayer of this layer"];
    }

    [self insertSublayer: layer atIndex: (unsigned int) (above ? index + 1 : index)];
    [layer release];
}

- (void) replaceSublayer: (CALayer *) layer with: (CALayer *) other {
    if (layer == other)
        return;
    if ([NS_EXTRA(CALayer, self)->_sublayers indexOfObjectIdenticalTo: layer] == NSNotFound)
        return;
    if (other == nil) {
        [layer removeFromSuperlayer];
        return;
    }

    [other retain];
    if ([other superlayer] != nil)
        [other removeFromSuperlayer];

    NSMutableArray *layers = [NS_EXTRA(CALayer, self)->_sublayers mutableCopy];
    [layers replaceObjectAtIndex: [layers indexOfObjectIdenticalTo: layer]
                      withObject: other];
    // Clears the replaced layer's superlayer and context.
    [self setSublayers: layers];
    [layers release];
    [other release];
    [self _startContextTimer];
}

// The pixels of a bitmap for a length of a layer
static size_t pixelsForLength(CGFloat length, CGFloat scale) {
    CGFloat pixels = MAX(length, 0) * scale;
    // A third of a point times three is not exactly one: that must not add a pixel, which would blur the content.
    if (scale != 1 && fabs(pixels - round(pixels)) < 1e-3)
        pixels = round(pixels);
    return (size_t) ceil(pixels);
}

// Draws the layer's content with -drawInContext: (or the delegate's
// -drawLayer:inContext:) into a bitmap with contentsScale pixels for each point of the
// contents extent (the bounds for most layers) and makes that the
// layer's contents, which the renderer uploads as a texture. A delegate that
// implements -displayLayer: sets the contents itself instead.
// While an animation of a value it draws from runs, the presentation copy draws, so that the
// drawing code reads the animated value from self (observed on macOS 26.7.3).
- (void) display {
    BOOL animated = _CALayerRedrawsForAnimations(self, [self convertTime: CACurrentMediaTime() fromLayer: nil], NULL);
    NS_EXTRA(CALayer, self)->_showsAnimation = animated;

    if (![self _drawsOwnContent] &&
        [NS_EXTRA(CALayer, self)->_delegate respondsToSelector: @selector(displayLayer:)]) {
        [NS_EXTRA(CALayer, self)->_delegate displayLayer: self];
        return;
    }

    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        CALayer *drawn = animated ? [self presentationLayer] ?: self : self;
        // The extent of a shape layer has to hold the path of the copy that draws.
        if ([self isKindOfClass: [CAShapeLayer class]])
            [(CAShapeLayer *) self _setDrawnValues: drawn != self ? (CAShapeLayer *) drawn : nil];
        CGFloat scale;
        CGImageRef image = [self _newImageOf: drawn extent: [self _contentsExtent] scale: &scale];
        [self setContents: (id) image];
        if (image != NULL) {
            if (scale < NS_EXTRA(CALayer, self)->_contentsScale)
                NS_EXTRA(CALayer, self)->_reducedScale = scale;
            CGImageRelease(image);
        }
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }
}

- (CGImageRef) _newImageOf: (CALayer *) drawn extent: (CGRect) extent scale: (CGFloat *) usedScale {
    CGFloat scale = MAX(NS_EXTRA(CALayer, self)->_contentsScale, 0); // without a positive scale there are no pixels
    // OpenGL does not take larger textures everywhere: a very large layer gets fewer pixels for a point, but not less than one.
    CGFloat longest = MAX(extent.size.width, extent.size.height);
    if (scale > 1 && longest * scale > 16384)
        scale = MAX(16384 / longest, 1);
    *usedScale = scale;
    size_t width = CGRectIsNull(extent) ? 0 : pixelsForLength(extent.size.width, scale);
    size_t height = CGRectIsNull(extent) ? 0 : pixelsForLength(extent.size.height, scale);
    if (width == 0 || height == 0)
        return NULL;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(
            NULL, width, height, 8, 0, colorSpace,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(colorSpace);
    // Too large for a bitmap: like an empty layer, it is not drawn and keeps no earlier contents (macOS 26.7.3).
    if (context == NULL)
        return NULL;

    CGContextClearRect(context, CGRectMake(0, 0, width, height));
    // Layer coordinates: the extent's origin (the bounds origin, unless the layer
    // draws outside its bounds) is the bitmap's bottom-left corner, or its
    // top-left corner when the layer's content is flipped.
    if ([self contentsAreFlipped]) {
        CGContextTranslateCTM(context, 0, height);
        CGContextScaleCTM(context, 1, -1);
    }
    if (scale != 1)
        CGContextScaleCTM(context, scale, scale);
    CGContextTranslateCTM(context, -extent.origin.x, -extent.origin.y);
    // what drawing reads stays alive while other threads set new values
    const uint64_t frame = CAFrameBegin();
    @try {
        NSAutoreleasePool *pool = [NSAutoreleasePool new];
        [drawn drawInContext: context];
        [pool drain];
    } @finally {
        CAFrameEnd(frame);
    }

    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return image;
}

- (void) displayIfNeeded {
    if (NS_EXTRA(CALayer, self)->_needsDisplay) {
        NS_EXTRA(CALayer, self)->_needsDisplay = NO;
        [self display];
    }
}

- (void) _displayIfNeededAtTime: (CFTimeInterval) time {
    BOOL ended = NO;
    BOOL animated = _CALayerRedrawsForAnimations(self, time, &ended);

    // Without the animation it draws the value of its property again. The final value of an
    // animation that has ended is drawn once, as new contents ask for another frame.
    if (animated ? !ended || !NS_EXTRA(CALayer, self)->_showsFinalValue : NS_EXTRA(CALayer, self)->_showsAnimation)
        NS_EXTRA(CALayer, self)->_needsDisplay = YES;
    NS_EXTRA(CALayer, self)->_showsAnimation = animated;
    NS_EXTRA(CALayer, self)->_showsFinalValue = ended;
    [self displayIfNeeded];
}

- (void) layoutSublayers {
    if ([NS_EXTRA(CALayer, self)->_delegate respondsToSelector: @selector(layoutSublayersOfLayer:)])
        [NS_EXTRA(CALayer, self)->_delegate layoutSublayersOfLayer: self];
    else if ([NS_EXTRA(CALayer, self)->_layoutManager respondsToSelector: @selector(layoutSublayersOfLayer:)])
        [NS_EXTRA(CALayer, self)->_layoutManager layoutSublayersOfLayer: self];
}

- (void) layoutIfNeeded {
    if (NS_EXTRA(CALayer, self)->_needsLayout) {
        NS_EXTRA(CALayer, self)->_needsLayout = NO;
        BOOL wasLayingOut = NS_EXTRA(CALayer, self)->_isLayingOut;
        NS_EXTRA(CALayer, self)->_isLayingOut = YES;
        @try {
            [self layoutSublayers];
        } @finally {
            NS_EXTRA(CALayer, self)->_isLayingOut = wasLayingOut;
        }
    }
    NSArray *children = [NS_EXTRA(CALayer, self)->_sublayers copy];
    for (CALayer *child in children)
        [child layoutIfNeeded];
    [children release];
    [NS_EXTRA(CALayer, self)->_mask layoutIfNeeded];
}

// A change of the sublayers or of the bounds asks for a layout.
// QUIRK: not when it is made inside the layer's own -layoutSublayers, where only -setNeedsLayout itself asks for
// another one. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2), counting the
// -layoutSublayers calls after each kind of change. Test: tests/quartzcore-change-inside-layout.m
- (void) _setNeedsLayoutForChange {
    if (!NS_EXTRA(CALayer, self)->_isLayingOut)
        [self setNeedsLayout];
}

- (void) setNeedsLayout {
    NS_EXTRA(CALayer, self)->_needsLayout = YES;
    [self _startContextTimer];
}

- (BOOL) needsLayout {
    return NS_EXTRA(CALayer, self)->_needsLayout;
}

- (BOOL) isGeometryFlipped {
    return NS_EXTRA(CALayer, self)->_geometryFlipped;
}

- (void) setGeometryFlipped: (BOOL) value {
    if (NS_EXTRA(CALayer, self)->_geometryFlipped == value)
        return;
    NS_EXTRA(CALayer, self)->_geometryFlipped = value;
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) contentsAreFlipped {
    BOOL flipped = NO;

    for (CALayer *layer = self; layer != nil; layer = NS_EXTRA(CALayer, layer)->_superlayer)
        flipped ^= NS_EXTRA(CALayer, layer)->_geometryFlipped;
    return flipped;
}

// Maps the layer's coordinates to those of its superlayer, after the
// superlayer's sublayerTransform, or, for a layer without one, to the space
// the layer is placed in. This is the geometry CARenderer draws with:
// - the bounds origin is removed and a geometryFlipped layer is flipped
//   within its bounds;
// - the anchor point goes to the position, through the layer's transform;
// - the superlayer's sublayerTransform applies about its anchor point, in
//   its own coordinates.
static CATransform3D layerToSuperlayerTransform(CALayer *layer) {
    CGRect bounds = NS_EXTRA(CALayer, layer)->_bounds;
    CGPoint anchor = NS_EXTRA(CALayer, layer)->_anchorPoint;
    CGPoint position = NS_EXTRA(CALayer, layer)->_position;
    CATransform3D m = CATransform3DMakeTranslation(-bounds.origin.x, -bounds.origin.y, 0);

    if (NS_EXTRA(CALayer, layer)->_geometryFlipped) {
        m = CATransform3DConcat(m, CATransform3DMakeScale(1, -1, 1));
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(0, bounds.size.height, 0));
    }
    m = CATransform3DConcat(m, CATransform3DMakeTranslation(-bounds.size.width * anchor.x,
                                                            -bounds.size.height * anchor.y, 0));
    m = CATransform3DConcat(m, NS_EXTRA(CALayer, layer)->_transform);
    m = CATransform3DConcat(m, CATransform3DMakeTranslation(position.x, position.y, 0));

    CALayer *superlayer = NS_EXTRA(CALayer, layer)->_superlayer;
    if (superlayer != nil) {
        CATransform3D sublayerTransform = NS_EXTRA(CALayer, superlayer)->_sublayerTransform;
        if (!CATransform3DIsIdentity(sublayerTransform)) {
            CGRect superBounds = NS_EXTRA(CALayer, superlayer)->_bounds;
            CGPoint superAnchor = NS_EXTRA(CALayer, superlayer)->_anchorPoint;
            CGFloat ax = superBounds.origin.x + superBounds.size.width * superAnchor.x;
            CGFloat ay = superBounds.origin.y + superBounds.size.height * superAnchor.y;
            m = CATransform3DConcat(m, CATransform3DMakeTranslation(-ax, -ay, 0));
            m = CATransform3DConcat(m, sublayerTransform);
            m = CATransform3DConcat(m, CATransform3DMakeTranslation(ax, ay, 0));
        }
    }
    return m;
}

// Maps the layer's coordinates to the space its tree's root layer is placed
// in. A nil layer stands for that space.
static CATransform3D layerToTreeSpaceTransform(CALayer *layer) {
    CATransform3D m = CATransform3DIdentity;
    for (; layer != nil; layer = NS_EXTRA(CALayer, layer)->_superlayer)
        m = CATransform3DConcat(m, layerToSuperlayerTransform(layer));
    return m;
}

// The transform from the coordinates of one layer to another's. Layers of
// different trees are related through the space their roots are placed in.
static CATransform3D transformBetweenLayers(CALayer *from, CALayer *to) {
    return CATransform3DConcat(layerToTreeSpaceTransform(from),
                               CATransform3DInvert(layerToTreeSpaceTransform(to)));
}

static CGPoint applyToPoint(CATransform3D m, CGPoint p) {
    CGFloat w = p.x * m.m14 + p.y * m.m24 + m.m44;
    CGFloat x = p.x * m.m11 + p.y * m.m21 + m.m41;
    CGFloat y = p.x * m.m12 + p.y * m.m22 + m.m42;
    if (w != 0 && w != 1) {
        x /= w;
        y /= w;
    }
    return CGPointMake(x, y);
}

// The bounding box of the rect's corners.
static CGRect applyToRect(CATransform3D m, CGRect rect) {
    if (CGRectIsNull(rect))
        return rect;
    CGPoint corners[4] = {
        applyToPoint(m, CGPointMake(CGRectGetMinX(rect), CGRectGetMinY(rect))),
        applyToPoint(m, CGPointMake(CGRectGetMaxX(rect), CGRectGetMinY(rect))),
        applyToPoint(m, CGPointMake(CGRectGetMinX(rect), CGRectGetMaxY(rect))),
        applyToPoint(m, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect))),
    };
    CGFloat minX = corners[0].x, maxX = corners[0].x;
    CGFloat minY = corners[0].y, maxY = corners[0].y;
    for (int i = 1; i < 4; i++) {
        minX = MIN(minX, corners[i].x);
        maxX = MAX(maxX, corners[i].x);
        minY = MIN(minY, corners[i].y);
        maxY = MAX(maxY, corners[i].y);
    }
    return CGRectMake(minX, minY, maxX - minX, maxY - minY);
}

// Whether the layer itself can be what a point hits, and not only its sublayers
- (BOOL) _isHitItself {
    return YES;
}

// The farthest descendant at the point, which is in the coordinates of the superlayer.
// QUIRK: a fully transparent layer is not hit, a sublayer outside of its superlayer is unless the superlayer masks to its
// bounds, and a mask layer cuts off what is outside of its bounds. Not documented. Evidence: black-box observation on
// macOS 10.14.4, 26.7.3 and 27.3 (tier 2). Test: test_quirk_layer_hit_test in tests/appkit-controls-properties.m
- (CALayer *) hitTest: (CGPoint) point {
    if ([self isHidden] || ![self allowsHitTesting] || [self opacity] <= 0)
        return nil;

    CGPoint local = [self convertPoint: point fromLayer: [self superlayer]];
    BOOL inside = [self containsPoint: local];
    CALayer *mask = [self mask];

    if ((!inside && [self masksToBounds]) ||
        (mask != nil && ![mask containsPoint: [mask convertPoint: local fromLayer: self]]))
        return nil;

    CALayer *best = nil;
    CGFloat bestZ = 0;
    for (CALayer *child in [[self sublayers] reverseObjectEnumerator]) {
        CGFloat z = [child zPosition];
        if (best != nil && z <= bestZ)
            continue;
        CALayer *hit = [child hitTest: local];
        if (hit != nil) {
            best = hit;
            bestZ = z;
        }
    }
    return best ?: (inside && [self _isHitItself] ? self : nil);
}

// The point is in the layer's own coordinates; whether it is hidden does not matter.
- (BOOL) containsPoint: (CGPoint) point {
    return CGRectContainsPoint([self bounds], point);
}

// The size of the frame, as observed on macOS 26.7.3.
- (CGSize) preferredFrameSize {
    return [self frame].size;
}

- (CGPoint) convertPoint: (CGPoint) point fromLayer: (CALayer *) layer {
    return applyToPoint(transformBetweenLayers(layer, self), point);
}

- (CGPoint) convertPoint: (CGPoint) point toLayer: (CALayer *) layer {
    return applyToPoint(transformBetweenLayers(self, layer), point);
}

- (CGRect) convertRect: (CGRect) rect fromLayer: (CALayer *) layer {
    return applyToRect(transformBetweenLayers(layer, self), rect);
}

- (CGRect) convertRect: (CGRect) rect toLayer: (CALayer *) layer {
    return applyToRect(transformBetweenLayers(self, layer), rect);
}
// CAMediaTiming: a layer's local time is (parent time - beginTime) * speed +
// timeOffset, and the root layer's parent time is the absolute time
// (CACurrentMediaTime). A layer whose speed is 0 holds its local time at
// timeOffset, so its parent's time for it is taken to be its beginTime.
static CFTimeInterval localTimeToParent(CALayer *layer, CFTimeInterval time) {
    float speed = NS_EXTRA(CALayer, layer)->_speed;
    CFTimeInterval begin = NS_EXTRA(CALayer, layer)->_beginTime;
    if (speed == 0)
        return begin;
    return (time - NS_EXTRA(CALayer, layer)->_timeOffset) / speed + begin;
}

static CFTimeInterval parentTimeToLocal(CALayer *layer, CFTimeInterval time) {
    return (time - NS_EXTRA(CALayer, layer)->_beginTime) * NS_EXTRA(CALayer, layer)->_speed
        + NS_EXTRA(CALayer, layer)->_timeOffset;
}

static CFTimeInterval absoluteTimeFromLayer(CALayer *layer, CFTimeInterval time) {
    for (; layer != nil; layer = NS_EXTRA(CALayer, layer)->_superlayer)
        time = localTimeToParent(layer, time);
    return time;
}

static CFTimeInterval layerTimeFromAbsolute(CALayer *layer, CFTimeInterval time) {
    if (layer == nil)
        return time;
    return parentTimeToLocal(layer, layerTimeFromAbsolute(NS_EXTRA(CALayer, layer)->_superlayer, time));
}

- (CFTimeInterval) _localTimeForParentTime: (CFTimeInterval) time {
    return parentTimeToLocal(self, time);
}

- (CFTimeInterval) convertTime: (CFTimeInterval) time fromLayer: (CALayer *) layer {
    return layerTimeFromAbsolute(self, absoluteTimeFromLayer(layer, time));
}

- (CFTimeInterval) convertTime: (CFTimeInterval) time toLayer: (CALayer *) layer {
    return layerTimeFromAbsolute(layer, absoluteTimeFromLayer(self, time));
}

- (CFTimeInterval) beginTime {
    return NS_EXTRA(CALayer, self)->_beginTime;
}

- (void) setBeginTime: (CFTimeInterval) value {
    if (NS_EXTRA(CALayer, self)->_beginTime == value)
        return;
    NS_EXTRA(CALayer, self)->_beginTime = value;
    // The animations show another moment, also when the last frame has been drawn.
    [self _startContextTimer];
}

- (CFTimeInterval) duration {
    return NS_EXTRA(CALayer, self)->_duration;
}

- (void) setDuration: (CFTimeInterval) value {
    NS_EXTRA(CALayer, self)->_duration = value;
}

- (CFTimeInterval) timeOffset {
    return NS_EXTRA(CALayer, self)->_timeOffset;
}

- (void) setTimeOffset: (CFTimeInterval) value {
    if (NS_EXTRA(CALayer, self)->_timeOffset == value)
        return;
    NS_EXTRA(CALayer, self)->_timeOffset = value;
    [self _startContextTimer];
}

- (CFTimeInterval) repeatDuration {
    return NS_EXTRA(CALayer, self)->_repeatDuration;
}

- (void) setRepeatDuration: (CFTimeInterval) value {
    NS_EXTRA(CALayer, self)->_repeatDuration = value;
}

- (float) speed {
    return NS_EXTRA(CALayer, self)->_speed;
}

- (void) setSpeed: (float) value {
    if (NS_EXTRA(CALayer, self)->_speed == value)
        return;
    NS_EXTRA(CALayer, self)->_speed = value;
    [self _startContextTimer];
}

- (float) repeatCount {
    return NS_EXTRA(CALayer, self)->_repeatCount;
}

- (void) setRepeatCount: (float) value {
    NS_EXTRA(CALayer, self)->_repeatCount = value;
}

- (BOOL) autoreverses {
    return NS_EXTRA(CALayer, self)->_autoreverses;
}

- (void) setAutoreverses: (BOOL) value {
    NS_EXTRA(CALayer, self)->_autoreverses = value;
}

- (CAMediaTimingFillMode) fillMode {
    return NS_EXTRA(CALayer, self)->_fillMode;
}

- (void) setFillMode: (CAMediaTimingFillMode) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_fillMode, value);
}

// The part of the layer's bounds that shows through the scroll layers above it
// (a layer outside any scroll layer shows all of its bounds; clipping by
// masksToBounds does not count).
- (CGRect) visibleRect {
    CGRect visible = [self bounds];
    for (CALayer *ancestor = [self superlayer]; ancestor != nil;
         ancestor = [ancestor superlayer]) {
        if (![ancestor isKindOfClass: [CAScrollLayer class]])
            continue;
        visible = CGRectIntersection(
                visible, [self convertRect: [ancestor bounds] fromLayer: ancestor]);
        if (CGRectIsNull(visible))
            return CGRectZero;
    }
    return visible;
}

- (BOOL) needsDisplayOnBoundsChange {
    return NS_EXTRA(CALayer, self)->_needsDisplayOnBoundsChange;
}

- (void) setNeedsDisplayOnBoundsChange: (BOOL) value {
    NS_EXTRA(CALayer, self)->_needsDisplayOnBoundsChange = value;
}

- (BOOL) needsLayoutOnGeometryChange {
    return NS_EXTRA(CALayer, self)->_needsLayoutOnGeometryChange;
}

- (void) setNeedsLayoutOnGeometryChange: (BOOL) value {
    NS_EXTRA(CALayer, self)->_needsLayoutOnGeometryChange = value;
}

- (void) drawInContext: (CGContextRef) context {
    if ([NS_EXTRA(CALayer, self)->_delegate respondsToSelector: @selector(drawLayer:inContext:)])
        [NS_EXTRA(CALayer, self)->_delegate drawLayer: self inContext: context];
}

// Private method that WebKit sends while a layer draws, for the region of the layer being drawn; without one it draws
// the whole clip of the context. Cocotron redraws a layer completely, so there is no smaller region: NULL, which is
// also what macOS 26.7.3 answers for a layer outside drawing and for one drawn with -display outside a window (black
// box).
- (void *) regionBeingDrawn {
    return NULL;
}

- (BOOL) needsDisplay {
    return NS_EXTRA(CALayer, self)->_needsDisplay;
}

- (void) removeFromSuperlayer {
    // the superlayer may be the only owner
    [self retain];
    [NS_EXTRA(CALayer, self)->_superlayer _removeSublayer: self];
    NS_EXTRA(CALayer, self)->_superlayer = nil;
    [self _setContext: nil];
    [self release];
}

// macOS 26.7.3 calls -setNeedsDisplayInRect: with CGRectInfinite here and never the other way round (black box).
// Qt's Metal layer overrides both methods in the same direction, so the reverse never returns.
// Test: tests/quartzcore-layer-setneedsdisplay-dispatch.m
- (void) setNeedsDisplay {
    [self setNeedsDisplayInRect: CGRectInfinite];
}

- (void) setNeedsDisplayInRect: (CGRect) rect {
    NS_EXTRA(CALayer, self)->_needsDisplay = YES;
    [self _markShadowChanged];
    // Get a frame rendered: the context's timer renders, presents, and stops
    // again once no animations are running.
    [self _startContextTimer];
}

static inline void updateHasAnimationsLocked(CALayer *self) {
    NS_EXTRA(CALayer, self)->_showsFinalValue = NO; // another animation may show now
    NSMutableDictionary *animations = NS_EXTRA(CALayer, self)->_animations;
    BOOL has = animations != nil && [animations count] > 0;
    __atomic_store_n(&NS_EXTRA(CALayer, self)->_hasAnimations, has, __ATOMIC_RELEASE);
    // A shadow that a frame makes now may show an animation that has gone.
    if (!has)
        [self _markShadowChanged];
}

static void removeAnimationLocked(CALayer *self, NSString *key) {
    [NS_EXTRA(CALayer, self)->_animations removeObjectForKey: key];
    [NS_EXTRA(CALayer, self)->_animationKeys removeObject: key];
}

- (BOOL) _hasAnyAnimations {
    return __atomic_load_n(&NS_EXTRA(CALayer, self)->_hasAnimations, __ATOMIC_ACQUIRE);
}

- (NSMutableDictionary *) _animationEntriesCreatingIfNeeded: (BOOL) create {
    NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
    if (entries == nil && create) {
        entries = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &CALayerAnimationEntriesKey, entries, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return entries;
}

- (BOOL) _hasActiveAnimations {
    if (![self _hasAnyAnimations])
        return NO;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        for (_CALayerAnimationEntry *entry in [entries allValues]) {
            if (!entry->_didStop)
                return YES;
        }
        return NO;
    }
}

- (CFTimeInterval) _nextAnimationTimeFrom: (CFTimeInterval) time steps: (BOOL) steps {
    CFTimeInterval next = INFINITY;
    if (![self _hasAnyAnimations])
        return next;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        for (_CALayerAnimationEntry *entry in [entries allValues]) {
            if (!entry->_didStop)
                next = MIN(next, MAX(steps ? [entry->_animation _nextStepFrom: time] : time,
                                     [entry->_animation beginTime]));
        }
    }
    return next;
}

- (CFTimeInterval) _nextAnimationTimeFrom: (CFTimeInterval) time {
    return [self _nextAnimationTimeFrom: time steps: NO];
}

- (CFTimeInterval) _nextAnimationStepFrom: (CFTimeInterval) time {
    return [self _nextAnimationTimeFrom: time steps: YES];
}

- (void) _stepAnimationForKey: (NSString *) key
                  currentTime: (CFTimeInterval) currentTime
            effectiveDuration: (CFTimeInterval) effectiveDuration
{
    _CALayerAnimationEntry *entry = nil;
    BOOL shouldStart = NO;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        entry = [[entries objectForKey: key] retain];
        if (entry == nil || entry->_didStop) {
            [entry release];
            return;
        }
        if (!entry->_didStart) {
            entry->_didStart = YES;
            shouldStart = YES;
        }
    }

    if (shouldStart)
        [entry notifyDidStart];

    BOOL shouldStop = NO;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        if ([entries objectForKey: key] != entry || entry->_didStop) {
            [entry release];
            return;
        }
        if (isfinite(effectiveDuration) &&
            currentTime > [entry->_animation beginTime] + effectiveDuration) {
            if ([entry->_animation isRemovedOnCompletion]) {
                [entries removeObjectForKey: key];
                removeAnimationLocked(self, key);
                updateHasAnimationsLocked(self);
            }
            shouldStop = YES;
        }
    }

    if (shouldStop) {
        // One that began and ended since the last frame may leave its final value
        markChanged(self);
        CATransition *running = nil;
        [self _transitionSnapshot: &running];
        [entry notifyDidStopFinished: YES];
    }
    [entry release];
}

- (void) addAnimation: (CAAnimation *) animation forKey: (NSString *) key {
    // The layer keeps a copy: later changes of the original do not reach it, and the original can be added again.
    animation = [[animation copy] autorelease];
    // The animation is recorded for any layer, also one that is not part of a
    // hosted layer tree; the context, if there is one, starts driving it.
    if (animation == nil)
        return;

    // GUESS: the old state of a transition is the layer's state when the
    // transition is added; changes made before that in the same transaction
    // are not seen.
    if ([animation isKindOfClass: [CATransition class]])
        [self _captureTransitionSnapshot: (CATransition *) animation];

    NSString *normalizedKey = key != nil ? [[key copy] autorelease] : nil;
    _CALayerAnimationEntry *entry = [[_CALayerAnimationEntry alloc] initWithAnimation: animation];
    _CALayerAnimationEntry *replaced = nil;

    @synchronized(self) {
        if (normalizedKey == nil) {
            static uint64_t anonSeq = 0;
            normalizedKey = [NSString stringWithFormat: @"__CAAnimation_%llu", (unsigned long long) ++anonSeq];
        }
        NSMutableDictionary *entries = [self _animationEntriesCreatingIfNeeded: YES];
        replaced = [[entries objectForKey: normalizedKey] retain];
        if (replaced != nil) {
            [entries removeObjectForKey: normalizedKey];
            removeAnimationLocked(self, normalizedKey);
        }
    }
    if (replaced != nil) {
        [replaced notifyDidStopFinished: NO];
        [replaced release];
    }

    _CALayerAnimationEntry *reentrant = nil;
    @synchronized(self) {
        NSMutableDictionary *entries = [self _animationEntriesCreatingIfNeeded: YES];
        reentrant = [[entries objectForKey: normalizedKey] retain];
        if (reentrant != nil) {
            [entries removeObjectForKey: normalizedKey];
            removeAnimationLocked(self, normalizedKey);
        }
        [entries setObject: entry forKey: normalizedKey];
        if (NS_EXTRA(CALayer, self)->_animations == nil) {
            NS_EXTRA(CALayer, self)->_animations = [[NSMutableDictionary alloc] init];
            NS_EXTRA(CALayer, self)->_animationKeys = [[NSMutableArray alloc] init];
        }
        [NS_EXTRA(CALayer, self)->_animations setObject: animation forKey: normalizedKey];
        [NS_EXTRA(CALayer, self)->_animationKeys addObject: normalizedKey];
        updateHasAnimationsLocked(self);
        if (NS_EXTRA(CALayer, self)->_context != nil) {
            NSArray *holds = [CATransaction _holdsForAnimation];
            if (holds != nil)
                [entry attachHolds: holds];
        }
    }
    [entry release];
    if (reentrant != nil) {
        [reentrant notifyDidStopFinished: NO];
        [reentrant release];
    }
    [self _startContextTimer];
}

- (CAAnimation *) animationForKey: (NSString *) key {
    if (key == nil || ![self _hasAnyAnimations])
        return nil;
    @synchronized(self) {
        return [[[NS_EXTRA(CALayer, self)->_animations objectForKey: key] retain] autorelease];
    }
}

- (void) removeAllAnimations {
    if (![self _hasAnyAnimations])
        return;
    NSArray *allEntries = nil;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        allEntries = [[entries allValues] copy];
        [entries removeAllObjects];
        [NS_EXTRA(CALayer, self)->_animations removeAllObjects];
        [NS_EXTRA(CALayer, self)->_animationKeys removeAllObjects];
        updateHasAnimationsLocked(self);
    }
    markChanged(self);
    [self _discardTransitionSnapshot];
    for (_CALayerAnimationEntry *entry in allEntries)
        [entry notifyDidStopFinished: NO];
    [allEntries release];
    [self _startContextTimer];
}

- (void) removeAnimationForKey: (NSString *) key {
    if (key == nil || ![self _hasAnyAnimations])
        return;
    _CALayerAnimationEntry *entry = nil;
    @synchronized(self) {
        NSMutableDictionary *entries = objc_getAssociatedObject(self, &CALayerAnimationEntriesKey);
        entry = [[entries objectForKey: key] retain];
        if (entry != nil)
            [entries removeObjectForKey: key];
        removeAnimationLocked(self, key);
        updateHasAnimationsLocked(self);
    }
    markChanged(self);
    CATransition *running = nil;
    [self _transitionSnapshot: &running];
    if (entry != nil) {
        [entry notifyDidStopFinished: NO];
        [entry release];
    }
    [self _startContextTimer];
}

// In the order the animations apply in: the one added last comes last.
- (NSArray *) animationKeys {
    if (![self _hasAnyAnimations])
        return [NSArray array];
    @synchronized(self) {
        return [NSArray arrayWithArray: NS_EXTRA(CALayer, self)->_animationKeys];
    }
}

// A layer is a key-value coding container: it keeps a value for any key it has no property for, and
// such a key reads as nil until then (Core Animation Programming Guide, "Key-Value Coding
// Extensions"). Observed on macOS 26.7.3: setting nil removes the value, +defaultValueForKey: is
// not consulted for such keys, and neither -initWithLayer: nor archiving carries them over.
// Test: tests/quartzcore-kvc-arbitrary-keys.m.
- (void) setValue: (id) value forUndefinedKey: (NSString *) key {
    _CALayerSetValue(self, key, value);
}

- (id) valueForUndefinedKey: (NSString *) key {
    return [_CALayerValues(self) objectForKey: key];
}

// Whether a type encoding is that of a Core Graphics object (CGColorRef, CGPathRef).
static BOOL isCGObjectType(const char *type) {
    if (type[0] == 'r')
        type++;
    return strncmp(type, "^{CG", 4) == 0;
}

// Colours and paths are objects to key-value coding (Core Animation Programming Guide, "Key-Value
// Coding Extensions"; setValue:forKey:@"path" is how animation libraries set a shape layer's path),
// but not to the generic implementation, which would keep them beside the property. Observed on
// macOS 26.7.3 as well. Test: tests/quartzcore-shape-layer-animation.m.
static BOOL setCGObjectProperty(id self, id value, NSString *key) {
    if ([key length] == 0)
        return NO;
    SEL setter = NSSelectorFromString([NSString stringWithFormat: @"set%@%@:",
            [[key substringToIndex: 1] uppercaseString], [key substringFromIndex: 1]]);
    Method method = class_getInstanceMethod(object_getClass(self), setter);
    char type[64] = "";
    if (method == NULL || method_getNumberOfArguments(method) != 3)
        return NO;
    method_getArgumentType(method, 2, type, sizeof(type));
    if (!isCGObjectType(type))
        return NO;
    ((void (*)(id, SEL, const void *)) method_getImplementation(method))(self, setter, value);
    return YES;
}

static BOOL getCGObjectProperty(id self, NSString *key, id *value) {
    SEL getter = NSSelectorFromString(key);
    Method method = class_getInstanceMethod(object_getClass(self), getter);
    char type[64] = "";
    if (method == NULL || method_getNumberOfArguments(method) != 2)
        return NO;
    method_getReturnType(method, type, sizeof(type));
    if (!isCGObjectType(type))
        return NO;
    *value = (id) ((const void *(*) (id, SEL)) method_getImplementation(method))(self, getter);
    return YES;
}

- (void) setValue: (id) value forKey: (NSString *) key {
    if (![self _setDynamicValue: value forKey: key] && !setCGObjectProperty(self, value, key))
        [super setValue: value forKey: key];
}

- valueForKey: (NSString *) key {
    id dynamicValue;
    if ([self _getDynamicValue: &dynamicValue forKey: key])
        return dynamicValue;
    if (getCGObjectProperty(self, key, &dynamicValue))
        return dynamicValue;
    if ([key isEqualToString: @"bounds"])
        return [NSValue valueWithRect: NS_EXTRA(CALayer, self)->_bounds];
    if ([key isEqualToString: @"frame"])
        return [NSValue valueWithRect: [self frame]];
    if ([key isEqualToString: @"size"])
        return [NSValue valueWithSize: NSSizeFromCGSize([self size])];
    // Colours are objects to key-value coding, transforms NSValues.
    if ([key isEqualToString: @"backgroundColor"])
        return (id) NS_EXTRA(CALayer, self)->_backgroundColor;
    if ([key isEqualToString: @"borderColor"])
        return (id) NS_EXTRA(CALayer, self)->_borderColor;
    if ([key isEqualToString: @"shadowColor"])
        return (id) NS_EXTRA(CALayer, self)->_shadowColor;
    if ([key isEqualToString: @"transform"])
        return [NSValue valueWithCATransform3D: NS_EXTRA(CALayer, self)->_transform];
    if ([key isEqualToString: @"sublayerTransform"])
        return [NSValue valueWithCATransform3D: NS_EXTRA(CALayer, self)->_sublayerTransform];

    return [super valueForKey: key];
}

// Key paths into the struct-valued properties of a layer. NSValue does not
// support key-value coding of its members, so the members of these structs are
// read and written through the layer's accessors, which keeps their side
// effects (autoresizing, actions) in place. The result of splitting a path is
// the property (head) and the rest of the path (tail) within its struct.
typedef enum {
    CALayerStructNone,
    CALayerStructRect,
    CALayerStructPoint,
    CALayerStructSize,
    CALayerStructTransform,
} CALayerStructKind;

static CALayerStructKind CALayerStructKindOfKey(CALayer *layer, NSString *key) {
    const char *type = [layer _typeOfDynamicPropertyForKey: key];
    if (type != NULL)
        return strstr(type, "Rect=") != NULL            ? CALayerStructRect
               : strstr(type, "Point=") != NULL         ? CALayerStructPoint
               : strstr(type, "Size=") != NULL          ? CALayerStructSize
               : strstr(type, "CATransform3D=") != NULL ? CALayerStructTransform
                                                        : CALayerStructNone;
    if ([key isEqualToString: @"bounds"] || [key isEqualToString: @"frame"] ||
        [key isEqualToString: @"contentsRect"])
        return CALayerStructRect;
    if ([key isEqualToString: @"position"] || [key isEqualToString: @"anchorPoint"])
        return CALayerStructPoint;
    if ([key isEqualToString: @"shadowOffset"])
        return CALayerStructSize;
    if ([key isEqualToString: @"transform"] || [key isEqualToString: @"sublayerTransform"])
        return CALayerStructTransform;
    return CALayerStructNone;
}

static BOOL CALayerSplitKeyPath(CALayer *layer, NSString *path, NSString **head, NSString **tail) {
    NSRange dot = [path rangeOfString: @"."];

    if (dot.location == NSNotFound)
        return NO;
    *head = [path substringToIndex: dot.location];
    *tail = [path substringFromIndex: dot.location + 1];
    return CALayerStructKindOfKey(layer, *head) != CALayerStructNone;
}

// A key path through an array property goes to the first element with the name that comes next, as in
// sublayers.<name>.opacity or emitterCells.<name>.birthRate; plain key-value coding would go to every
// element. The index is NSNotFound when no element has the name, and rest is nil when the path ends at
// the element. Returns nil if the path does not lead through an array.
// QUIRK: an element without a name property ends the search. Observed on macOS 26.7.3.
// Tests: tests/quartzcore-named-key-paths.m, tests/quartzcore-emitter-cell-key-paths.m.
static NSArray *CALayerSplitNamedElementPath(id object, NSString *path, NSUInteger *index, NSString **rest) {
    NSRange dot = [path rangeOfString: @"."];

    if (dot.location == NSNotFound)
        return nil;
    NSArray *array = [object valueForKey: [path substringToIndex: dot.location]];
    if (![array isKindOfClass: [NSArray class]])
        return nil;

    NSString *name = [path substringFromIndex: dot.location + 1];
    dot = [name rangeOfString: @"."];
    *rest = dot.location != NSNotFound ? [name substringFromIndex: dot.location + 1] : nil;
    if (dot.location != NSNotFound)
        name = [name substringToIndex: dot.location];

    *index = NSNotFound;
    NSUInteger i = 0;
    for (id element in array) {
        if (![element respondsToSelector: @selector(name)])
            break;
        if ([[element name] isEqual: name]) {
            *index = i;
            break;
        }
        i++;
    }
    return array;
}

BOOL CALayerGetNamedElementPath(id object, NSString *path, id *value) {
    NSUInteger index;
    NSString *tail;
    NSArray *array = CALayerSplitNamedElementPath(object, path, &index, &tail);

    if (array == nil)
        return NO;
    *value = index != NSNotFound ? [array objectAtIndex: index] : nil;
    if (tail != nil)
        *value = [*value valueForKeyPath: tail];
    return YES;
}

BOOL CALayerSetNamedElementPath(id object, NSString *path, id value) {
    NSUInteger index;
    NSString *tail;
    NSArray *array = CALayerSplitNamedElementPath(object, path, &index, &tail);

    if (array == nil)
        return NO;
    if (index == NSNotFound)
        return YES;

    NSString *property = [path substringToIndex: [path rangeOfString: @"."].location];
    id element = [array objectAtIndex: index];
    if (tail != nil && ![property isEqualToString: @"filters"] && ![property isEqualToString: @"backgroundFilters"]) {
        [element setValue: value forKeyPath: tail];
        return YES;
    }
    // A path that ends at the element replaces it. A layer changes its filters on a copy as well, so the
    // object it was given stays the same.
    if (tail != nil) {
        element = [[element copy] autorelease];
        [element setValue: value forKeyPath: tail];
        value = element;
        [object _requestImplicitActionForKey: path];
    }
    NSMutableArray *changed = [NSMutableArray arrayWithArray: array];
    [changed replaceObjectAtIndex: index withObject: value];
    [object setValue: changed forKey: property];
    return YES;
}

static CGFloat *CALayerRectMember(CGRect *rect, NSString *tail) {
    if ([tail isEqualToString: @"origin.x"]) return &rect->origin.x;
    if ([tail isEqualToString: @"origin.y"]) return &rect->origin.y;
    if ([tail isEqualToString: @"size.width"]) return &rect->size.width;
    if ([tail isEqualToString: @"size.height"]) return &rect->size.height;
    return NULL;
}

id CALayerGetRectComponent(CGRect rect, NSString *tail) {
    if ([tail isEqualToString: @"origin"])
        return [NSValue valueWithPoint: NSMakePoint(rect.origin.x, rect.origin.y)];
    if ([tail isEqualToString: @"size"])
        return [NSValue valueWithSize: NSMakeSize(rect.size.width, rect.size.height)];
    CGFloat *member = CALayerRectMember(&rect, tail);
    return member != NULL ? [NSNumber numberWithDouble: *member] : nil;
}

BOOL CALayerSetRectComponent(CGRect *rect, NSString *tail, id value) {
    if ([tail isEqualToString: @"origin"]) {
        NSPoint origin = [value pointValue];
        rect->origin = CGPointMake(origin.x, origin.y);
        return YES;
    }
    if ([tail isEqualToString: @"size"]) {
        NSSize size = [value sizeValue];
        rect->size = CGSizeMake(size.width, size.height);
        return YES;
    }
    CGFloat *member = CALayerRectMember(rect, tail);
    if (member == NULL)
        return NO;
    *member = [value doubleValue];
    return YES;
}

// The member of a point or size addressed by the tail, or NULL.
static CGFloat *CALayerStructMember(CALayerStructKind kind, NSString *tail, CGPoint *point, CGSize *size) {
    if (kind == CALayerStructPoint) {
        if ([tail isEqualToString: @"x"]) return &point->x;
        if ([tail isEqualToString: @"y"]) return &point->y;
    } else if (kind == CALayerStructSize) {
        if ([tail isEqualToString: @"width"]) return &size->width;
        if ([tail isEqualToString: @"height"]) return &size->height;
    }
    return NULL;
}

static void CALayerGetStruct(NSValue *value, CALayerStructKind kind, CGRect *rect, CGPoint *point, CGSize *size) {
    if (kind == CALayerStructRect)
        *rect = NSRectToCGRect([value rectValue]);
    else if (kind == CALayerStructPoint)
        *point = NSPointToCGPoint([value pointValue]);
    else
        *size = NSSizeToCGSize([value sizeValue]);
}

static NSValue *CALayerStructValue(CALayerStructKind kind, CGRect *rect, CGPoint *point, CGSize *size) {
    if (kind == CALayerStructRect)
        return [NSValue valueWithRect: NSRectFromCGRect(*rect)];
    if (kind == CALayerStructPoint)
        return [NSValue valueWithPoint: NSPointFromCGPoint(*point)];
    return [NSValue valueWithSize: NSSizeFromCGSize(*size)];
}

// The scale and the rotation of a transform, which is a scale (and shear), then rotations about
// x, y and z, a translation and a perspective. `axes` are the axes the rotation gives.
// QUIRK (observed on macOS 26.7.3): the scales of a mirroring transform are all negated. The
// angle about y is at most a quarter turn, unless the rotation is about y alone.
static void transformParts(const CATransform3D *t, double scale[3], double angle[3], double axes[3][3]) {
    double rows[3][3] = {{t->m11, t->m12, t->m13}, {t->m21, t->m22, t->m23}, {t->m31, t->m32, t->m33}};
    int flat = -1, flats = 0;

    memcpy(axes, rows, sizeof(rows));
    for (int i = 0; i < 3; i++) {
        double *a = axes[i];
        for (int j = 0; j < i; j++) {
            const double *b = axes[j];
            double along = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
            for (int k = 0; k < 3; k++)
                a[k] -= along * b[k];
        }
        scale[i] = sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
        if (scale[i] < 1e-9) {
            scale[i] = 0;
            flat = i;
            flats++;
        }
        for (int k = 0; k < 3; k++)
            a[k] = scale[i] != 0 ? a[k] / scale[i] : 0;
    }
    if (flats > 1) {
        for (int i = 0; i < 9; i++)
            axes[i / 3][i % 3] = i % 4 == 0;
    } else {
        // The cross product of two axes is the third, or its opposite in a mirror image
        int last = flats == 1 ? flat : 2;
        const double *a = axes[(last + 1) % 3], *b = axes[(last + 2) % 3];
        double cross[3] = {a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]};

        if (flats == 1) {
            memcpy(axes[last], cross, sizeof(cross));
        } else if (cross[0] * axes[2][0] + cross[1] * axes[2][1] + cross[2] * axes[2][2] < 0) {
            for (int i = 0; i < 9; i++)
                axes[i / 3][i % 3] = -axes[i / 3][i % 3];
            for (int i = 0; i < 3; i++)
                scale[i] = -scale[i];
        }
    }

    double y = asin(MIN(MAX(-axes[0][2], -1), 1)), x, z = 0;

    if (cos(y) > 1e-7) {
        x = atan2(axes[1][2], axes[2][2]);
        z = atan2(axes[0][1], axes[0][0]);
    } else {
        x = atan2(-axes[2][1], axes[1][1]);
    }

    if (M_PI - fabs(x) < 1e-6 && M_PI - fabs(z) < 1e-6) {
        x = z = 0;
        y = (y < 0 ? -M_PI : M_PI) - y;
    }
    angle[0] = x;
    angle[1] = y;
    angle[2] = z;
}

// The part of a transform that a key path like transform.rotation.z or transform.scale.x
// addresses. Setting one leaves the others as they are.
BOOL CALayerTransformComponent(NSString *tail, CATransform3D *t, CGFloat *value, BOOL set) {
    static NSString *const names[] = {@"scale.x", @"scale.y", @"scale.z", @"rotation.x", @"rotation.y",
                                      @"rotation.z", @"translation.x", @"translation.y", @"translation.z",
                                      @"rotation", @"scale"};
    CGFloat *translation[3] = {&t->m41, &t->m42, &t->m43};
    CGFloat *rows[3] = {&t->m11, &t->m21, &t->m31};
    double scale[3], angle[3], axes[3][3];
    int part = 0;

    while (part < 11 && ![tail isEqualToString: names[part]])
        part++;
    if (part == 11)
        return NO;
    if (part >= 6 && part < 9) {
        if (set)
            *translation[part - 6] = *value;
        else
            *value = *translation[part - 6];
        return YES;
    }
    if (part == 9)
        part = 5;

    transformParts(t, scale, angle, axes);
    if (!set) {
        *value = part == 10 ? (scale[0] + scale[1] + scale[2]) / 3 : part < 3 ? scale[part] : angle[part - 3];
        return YES;
    }

    if (part < 3 || part == 10) {
        for (int i = 0; i < 3; i++) {
            if (part != 10 && part != i)
                continue;
            for (int k = 0; k < 4; k++)
                rows[i][k] = scale[i] != 0 ? rows[i][k] * *value / scale[i] : k < 3 ? axes[i][k] * *value : 0;
        }
        return YES;
    }

    // The perspective comes after the rotation: take it off, turn what is left from the old
    // rotation to the new one and put it back.
    CATransform3D linear = *t, perspective = CATransform3DIdentity, old = CATransform3DIdentity;
    CGFloat *back[3] = {&old.m11, &old.m21, &old.m31};

    linear.m14 = linear.m24 = linear.m34 = linear.m41 = linear.m42 = linear.m43 = 0;
    linear.m44 = 1;
    if ((t->m14 != 0 || t->m24 != 0 || t->m34 != 0) && scale[0] * scale[1] * scale[2] != 0) {
        CATransform3D inverse = CATransform3DInvert(linear);
        perspective.m14 = inverse.m11 * t->m14 + inverse.m12 * t->m24 + inverse.m13 * t->m34;
        perspective.m24 = inverse.m21 * t->m14 + inverse.m22 * t->m24 + inverse.m23 * t->m34;
        perspective.m34 = inverse.m31 * t->m14 + inverse.m32 * t->m24 + inverse.m33 * t->m34;
    }
    for (int i = 0; i < 3; i++) {
        for (int k = 0; k < 3; k++)
            back[k][i] = axes[i][k];
    }

    CATransform3D turned = linear;
    if (part == 5) {
        // The last rotation: only x and y change, and what is flat stays exactly flat
        turned = CATransform3DConcat(turned, CATransform3DMakeRotation(*value - angle[2], 0, 0, 1));
    } else {
        angle[part - 3] = *value;
        turned = CATransform3DConcat(turned, old);
        turned = CATransform3DConcat(turned, CATransform3DMakeRotation(angle[0], 1, 0, 0));
        turned = CATransform3DConcat(turned, CATransform3DMakeRotation(angle[1], 0, 1, 0));
        turned = CATransform3DConcat(turned, CATransform3DMakeRotation(angle[2], 0, 0, 1));
    }
    turned = CATransform3DConcat(turned, perspective);
    const CGFloat *from[3] = {&turned.m11, &turned.m21, &turned.m31};
    for (int i = 0; i < 3; i++)
        memcpy(rows[i], from[i], 4 * sizeof(CGFloat));
    return YES;
}

- valueForKeyPath: (NSString *) path {
    NSString *head, *tail;

    if (!CALayerSplitKeyPath(self, path, &head, &tail)) {
        id value;

        return CALayerGetNamedElementPath(self, path, &value) ? value : [super valueForKeyPath: path];
    }

    CALayerStructKind kind = CALayerStructKindOfKey(self, head);
    CGFloat v;

    if (kind == CALayerStructTransform) {
        CATransform3D t = [head isEqualToString: @"transform"]           ? [self transform]
                          : [head isEqualToString: @"sublayerTransform"] ? [self sublayerTransform]
                                                                         : [[self valueForKey: head] CATransform3DValue];

        if ([tail isEqualToString: @"translation"])
            return [NSValue valueWithSize: NSMakeSize(t.m41, t.m42)];
        if (CALayerTransformComponent(tail, &t, &v, NO))
            return [NSNumber numberWithDouble: v];
        return [super valueForKeyPath: path];
    }

    CGRect rect = CGRectZero;
    CGPoint point = CGPointZero;
    CGSize size = CGSizeZero;

    if (kind == CALayerStructRect)
        rect = [head isEqualToString: @"bounds"] ? [self bounds] : [head isEqualToString: @"frame"] ? [self frame] : [self contentsRect];
    else if (kind == CALayerStructPoint)
        point = [head isEqualToString: @"position"] ? [self position] : [self anchorPoint];
    else
        size = [self shadowOffset];
    if ([self _hasDynamicPropertyForKey: head])
        CALayerGetStruct([self valueForKey: head], kind, &rect, &point, &size);

    if (kind == CALayerStructRect) {
        id component = CALayerGetRectComponent(rect, tail);

        return component != nil ? component : [super valueForKeyPath: path];
    }

    CGFloat *member = CALayerStructMember(kind, tail, &point, &size);

    if (member == NULL)
        return [super valueForKeyPath: path];
    return [NSNumber numberWithDouble: *member];
}

- (void) setValue: (id) value forKeyPath: (NSString *) path {
    NSString *head, *tail;

    if (!CALayerSplitKeyPath(self, path, &head, &tail)) {
        if (CALayerSetNamedElementPath(self, path, value))
            markChanged(self); // the element may be a filter
        else
            [super setValue: value forKeyPath: path];
        return;
    }

    CALayerStructKind kind = CALayerStructKindOfKey(self, head);

    if (kind == CALayerStructTransform) {
        BOOL sublayer = [head isEqualToString: @"sublayerTransform"];
        BOOL own = sublayer || [head isEqualToString: @"transform"];
        CATransform3D t = sublayer ? [self sublayerTransform]
                          : own    ? [self transform]
                                   : [[self valueForKey: head] CATransform3DValue];
        CGFloat v = [value doubleValue];

        if ([tail isEqualToString: @"translation"]) {
            NSSize s = [value sizeValue];

            t.m41 = s.width;
            t.m42 = s.height;
        } else if (!CALayerTransformComponent(tail, &t, &v, YES)) {
            [super setValue: value forKeyPath: path];
            return;
        }
        if (!own)
            [self setValue: [NSValue valueWithCATransform3D: t] forKey: head];
        else if (sublayer)
            [self setSublayerTransform: t];
        else
            [self setTransform: t];
        return;
    }

    CGRect rect = CGRectZero;
    CGPoint point = CGPointZero;
    CGSize size = CGSizeZero;
    BOOL isPosition = [head isEqualToString: @"position"];

    if (kind == CALayerStructRect)
        rect = [head isEqualToString: @"bounds"] ? [self bounds] : [head isEqualToString: @"frame"] ? [self frame] : [self contentsRect];
    else if (kind == CALayerStructPoint)
        point = isPosition ? [self position] : [self anchorPoint];
    else
        size = [self shadowOffset];
    BOOL dynamic = [self _hasDynamicPropertyForKey: head];
    if (dynamic)
        CALayerGetStruct([self valueForKey: head], kind, &rect, &point, &size);

    if (kind == CALayerStructRect) {
        if (!CALayerSetRectComponent(&rect, tail, value)) {
            [super setValue: value forKeyPath: path];
            return;
        }
    } else {
        CGFloat *member = CALayerStructMember(kind, tail, &point, &size);

        if (member == NULL) {
            [super setValue: value forKeyPath: path];
            return;
        }
        *member = [value doubleValue];
    }

    if (dynamic)
        [self setValue: CALayerStructValue(kind, &rect, &point, &size) forKey: head];
    else if ([head isEqualToString: @"bounds"])
        [self setBounds: rect];
    else if ([head isEqualToString: @"frame"])
        [self setFrame: rect];
    else if ([head isEqualToString: @"contentsRect"])
        [self setContentsRect: rect];
    else if (isPosition)
        [self setPosition: point];
    else if ([head isEqualToString: @"anchorPoint"])
        [self setAnchorPoint: point];
    else
        [self setShadowOffset: size];
}

static id<CAAction> actionInStyle(NSDictionary *style, NSString *key) {
    for (; style != nil; style = [style objectForKey: @"style"]) {
        if (![style isKindOfClass: [NSDictionary class]])
            return nil;
        id actions = [style objectForKey: @"actions"];
        id action = [actions isKindOfClass: [NSDictionary class]]
                        ? [actions objectForKey: key] : nil;
        if (action != nil)
            return action;
    }
    return nil;
}

static NSDictionary *layerDefaults;

static void makeLayerDefaults(void) {
    CGColorRef black = CGColorCreateGenericRGB(0, 0, 0, 1);
    layerDefaults = [[NSDictionary alloc] initWithObjectsAndKeys:
            [NSNumber numberWithFloat: 1.0f], @"opacity",
            [NSValue valueWithPoint: NSMakePoint(0.5, 0.5)], @"anchorPoint",
            (id) black, @"borderColor",
            (id) black, @"shadowColor",
            [NSValue valueWithSize: NSMakeSize(0, -3)], @"shadowOffset",
            [NSNumber numberWithDouble: 3.0], @"shadowRadius",
            [NSValue valueWithRect: NSMakeRect(0, 0, 1, 1)], @"contentsRect",
            [NSValue valueWithRect: NSMakeRect(0, 0, 1, 1)], @"contentsCenter",
            [NSNumber numberWithDouble: 1.0], @"contentsScale",
            kCAGravityResize, @"contentsGravity",
            kCAContentsFormatRGBA8Uint, @"contentsFormat",
            kCAFilterLinear, @"minificationFilter",
            kCAFilterLinear, @"magnificationFilter",
            [NSNumber numberWithDouble: 1.0], @"rasterizationScale",
            [NSNumber numberWithInt: 15], @"edgeAntialiasingMask",
            kCACornerCurveCircular, @"cornerCurve",
            [NSNumber numberWithInt: 15], @"maskedCorners",
            [NSNumber numberWithFloat: 1.0f], @"speed",
            [NSNumber numberWithDouble: INFINITY], @"duration",
            kCAFillModeRemoved, @"fillMode",
            [NSNumber numberWithBool: NO], @"hidden",
            [NSNumber numberWithBool: NO], @"masksToBounds",
            [NSNumber numberWithBool: YES], @"doubleSided",
            [NSNumber numberWithBool: NO], @"geometryFlipped",
            [NSNumber numberWithBool: NO], @"opaque",
            [NSNumber numberWithBool: NO], @"contentsOpaque",
            [NSNumber numberWithBool: NO], @"needsDisplayOnBoundsChange",
            [NSNumber numberWithBool: YES], @"needsLayoutOnGeometryChange",
            [NSNumber numberWithBool: NO], @"drawsAsynchronously",
            [NSNumber numberWithBool: YES], @"allowsEdgeAntialiasing",
            [NSNumber numberWithBool: YES], @"allowsGroupOpacity",
            [NSNumber numberWithBool: YES], @"allowsGroupBlending",
            [NSNumber numberWithBool: YES], @"allowsDisplayCompositing",
            [NSNumber numberWithBool: YES], @"allowsHitTesting",
            [NSNumber numberWithBool: NO], @"shadowPathIsBounds",
            [NSNumber numberWithBool: NO], @"punchoutShadow",
            [NSNumber numberWithBool: NO], @"shouldRasterize",
            [NSNumber numberWithBool: NO], @"wantsExtendedDynamicRangeContent",
            nil];
    CGColorRelease(black);
}

// The default value of each property whose default is not zero or nil; YES/NO properties answer
// their default either way, and anything else gives nil. Values observed on macOS 26.7.3.
// Test: tests/quartzcore-kvc-arbitrary-keys.m.
+ (id) defaultValueForKey: (NSString *) key {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, makeLayerDefaults);
    return [layerDefaults objectForKey: key];
}

- (BOOL) shouldArchiveValueForKey: (NSString *) key {
    return YES;
}

// Whether a change of the property needs the layer redrawn; none of CALayer's own do.
+ (BOOL) needsDisplayForKey: (NSString *) key {
    return NO;
}

+ (BOOL) _redrawsForAnimationOfKey: (NSString *) key {
    return [self needsDisplayForKey: key];
}

+ (id<CAAction>) defaultActionForKey: (NSString *) key {
    return nil;
}

- (id<CAAction>) actionForKey: (NSString *) key {
    id<CAAction> action = nil;

    if ([NS_EXTRA(CALayer, self)->_delegate respondsToSelector: @selector(actionForLayer:forKey:)])
        action = [NS_EXTRA(CALayer, self)->_delegate actionForLayer: self forKey: key];
    if (action == nil)
        action = [NS_EXTRA(CALayer, self)->_actions objectForKey: key];
    if (action == nil)
        action = actionInStyle(NS_EXTRA(CALayer, self)->_style, key);
    if (action == nil)
        action = [[self class] defaultActionForKey: key];
    if (action != nil)
        return [(id) action isKindOfClass: [NSNull class]] ? nil : action;

    // QUIRK: the implicit action for a property change exists only while the
    // layer belongs to a layer tree hosted by a window (it has a layer
    // context). A layer outside such a tree returns nil, with or without an
    // explicitly begun transaction, so its property changes never animate.
    // The documentation does not say when implicit actions apply. Evidence:
    // black-box observation on macOS 26.7.3 (tier 2): a standalone layer, a
    // sublayer of a standalone root and an off-window view's backing layer
    // return nil from -actionForKey: and gain no animation keys, while a
    // sublayer in a window-hosted tree gets an implicit action. macOS 10.14.4
    // behaves the same.
    // Test: quartzcore-implicit-actions (standalone and window-hosted cases).
    if (NS_EXTRA(CALayer, self)->_context == nil)
        return nil;
    // Nor does a dynamic property of a subclass have one (observed on macOS 26.7.3).
    if ([self _hasDynamicPropertyForKey: key])
        return nil;

    CABasicAnimation *basic = [CABasicAnimation animationWithKeyPath: key];

    [basic setFromValue: [self valueForKeyPath: key]];
    // An implicit animation eases by the default curve unless the transaction
    // has a timing function, which the animation got when it was made.
    if ([basic timingFunction] == nil)
        [basic setTimingFunction: [CAMediaTimingFunction
                functionWithName: kCAMediaTimingFunctionDefault]];

    return basic;
}

- (NSNumber *) _textureId {
    return NS_EXTRA(CALayer, self)->_textureId;
}

- (void) _setTextureId: (NSNumber *) value {
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_textureId, value);
}

- (id) _textureContents {
    return NS_EXTRA(CALayer, self)->_textureContents;
}

- (void) _setTextureContents: (id) value {
    value = [value retain];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_textureContents, value);
}

- (uint32_t) _textureSeed {
    return NS_EXTRA(CALayer, self)->_textureSeed;
}

- (void) _setTextureSeed: (uint32_t) value {
    NS_EXTRA(CALayer, self)->_textureSeed = value;
}

- (CGSize) _texturePixelSize {
    return NS_EXTRA(CALayer, self)->_texturePixelSize;
}

- (void) _setTexturePixelSize: (CGSize) value {
    NS_EXTRA(CALayer, self)->_texturePixelSize = value;
}

- (BOOL) _drawsOwnContent {
    return NO;
}

- (BOOL) _roundsOwnContent {
    return NO;
}

- (BOOL) _drawLayerContents: (CGRect) bounds opacity: (CGFloat) opacity {
    return NO;
}

- (BOOL) _drawLayerContents: (CGRect) bounds
                    opacity: (CGFloat) opacity
                    flipped: (BOOL) flipped
{
    return [self _drawLayerContents: bounds opacity: opacity];
}

- (unsigned long) _drawnContentsState {
    return 0;
}

- (NSString *) contentsSwizzle {
    return NS_EXTRA(CALayer, self)->_contentsSwizzle;
}

- (void) setContentsSwizzle: (NSString *) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_contentsSwizzle, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_contentsSwizzle, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (NSString *) contentsScaling {
    return NS_EXTRA(CALayer, self)->_contentsScaling;
}

- (void) setContentsScaling: (NSString *) value {
    if (valuesEqual(NS_EXTRA(CALayer, self)->_contentsScaling, value))
        return;
    value = [value copy];
    CAReplaceObject((id *) &NS_EXTRA(CALayer, self)->_contentsScaling, value);
    [self _markShadowChanged];
}

- (CGColorRef) contentsMultiplyColor {
    return NS_EXTRA(CALayer, self)->_contentsMultiplyColor;
}

- (void) setContentsMultiplyColor: (CGColorRef) value {
    if (colorsEqual(NS_EXTRA(CALayer, self)->_contentsMultiplyColor, value))
        return;
    replaceColor(&NS_EXTRA(CALayer, self)->_contentsMultiplyColor, value);
    [self _markShadowChanged];
    [self _startContextTimer];
}

- (BOOL) wantsExtendedDynamicRangeContent {
    return NS_EXTRA(CALayer, self)->_layerWantsExtendedDynamicRangeContent;
}

- (void) setWantsExtendedDynamicRangeContent: (BOOL) value {
    NS_EXTRA(CALayer, self)->_layerWantsExtendedDynamicRangeContent = value;
}

- (CGFloat) contentsMaximumDesiredEDR {
    return NS_EXTRA(CALayer, self)->_contentsMaximumDesiredEDR;
}

- (void) setContentsMaximumDesiredEDR: (CGFloat) value {
    NS_EXTRA(CALayer, self)->_contentsMaximumDesiredEDR = value;
}

- (NSArray *) presentationModifiers {
    NSMutableArray *mods = NS_EXTRA(CALayer, self)->_presentationModifiers;
    return mods != nil ? [[mods copy] autorelease] : nil;
}

- (void) setPresentationModifiers: (NSArray *) modifiers {
    [NS_EXTRA(CALayer, self)->_presentationModifiers release];
    NS_EXTRA(CALayer, self)->_presentationModifiers = modifiers != nil ? [modifiers mutableCopy] : nil;
}

- (void) addPresentationModifier: (CAPresentationModifier *) modifier {
    if (modifier == nil)
        return;
    if (NS_EXTRA(CALayer, self)->_presentationModifiers == nil)
        NS_EXTRA(CALayer, self)->_presentationModifiers = [[NSMutableArray alloc] init];
    [NS_EXTRA(CALayer, self)->_presentationModifiers addObject: modifier];
}

- (void) removePresentationModifier: (CAPresentationModifier *) modifier {
    if (modifier == nil)
        return;
    [NS_EXTRA(CALayer, self)->_presentationModifiers removeObject: modifier];
}

@end

@implementation NSNull (CAActionAdditions)

- (void) runActionForKey: (NSString *) event
                  object: (id) anObject
               arguments: (NSDictionary *) dict
{
}

@end
