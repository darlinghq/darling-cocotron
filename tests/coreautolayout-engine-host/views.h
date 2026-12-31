// Copyright (C) 2026 Lubos Dolezel
//
// The views of the host test: what the engine asks of NSView and UIView, with their invalidation.
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutAnchor.h>
#include <map>
#include <vector>
@class HGuide;
static std::map<std::pair<id, const void *>, id> associated;
extern "C" id objc_getAssociatedObject(id object, const void *key) {
    auto found = associated.find(std::make_pair(object, key));
    return found == associated.end() ? nil : found->second;
}
extern "C" void objc_setAssociatedObject(id object, const void *key, id value, objc_AssociationPolicy) {
    id &held = associated[std::make_pair(object, key)];
    [value retain];
    id old = held;
    held = value;
    [old release];
}
static void dropAssociated(id object) {
    for (auto it = associated.begin(); it != associated.end();)
        if (it->first.first == object) { id v = it->second; it = associated.erase(it); [v release]; } else ++it;
}

@interface HView : NSObject {
@public
    HView *superview;
    NSMutableArray *subviews, *constraints, *guides, *privateConstraints, *privateGuides;
    NSRect frame;
    NSPoint boundsOrigin;
    BOOL translates, flipped, rtl, alone, ignoresOrigin, wraps, silentSize;
    NSUInteger mask;
    NSSize intrinsic;
    NSEdgeInsets insets, margins;
    float hugging[2], compression[2];
    CGFloat first, last;
    uint64_t invalidatedAt, changedAt, subtreeChangedAt;
    HGuide *content;    // stands for its edges in a constraint with a view inside
}
@end
@interface HGuide : NSObject {
@public
    HView *owner;
    NSRect frame;
    BOOL noFloor;
}
@end

@implementation HGuide
- (id) owningView { return owner; }
- (void) _layoutSetFrame: (NSRect) f { frame = f; }
- (BOOL) _layoutHasSizeFloor { return !noFloor; }
@end

@implementation HView
- (id) init {
    self = [super init];
    subviews = [NSMutableArray new]; constraints = [NSMutableArray new]; guides = [NSMutableArray new];
    privateConstraints = [NSMutableArray new]; privateGuides = [NSMutableArray new];
    intrinsic = NSMakeSize(-1, -1);
    hugging[0] = hugging[1] = 250; compression[0] = compression[1] = 750;
    return self;
}
- (void) dealloc {
    for (HView *v in subviews) v->superview = nil;
    for (NSLayoutConstraint *c in constraints) [c _detachFromOwner: self];
    for (NSLayoutConstraint *c in privateConstraints) [c _detachFromOwner: self];
    dropAssociated(self);
    [subviews release]; [constraints release]; [guides release]; [privateConstraints release]; [privateGuides release];
    [super dealloc];
}
- (void) stamp {
    changedAt = DarlingLayoutNextStamp();
    for (HView *v = self; v != nil; v = v->superview) v->subtreeChangedAt = changedAt;
}
- (void) changed {
    [self stamp];
    DarlingLayoutViewInputsChanged();
}
- (void) invalidate {
    [self stamp];
    invalidatedAt = DarlingLayoutIntrinsicSizeInvalidated();
}
- (uint64_t) _layoutChangedAt { return changedAt; }
- (uint64_t) _layoutSubtreeChangedAt { return subtreeChangedAt; }
- (NSArray *) constraints { return [[constraints copy] autorelease]; }
- (NSArray *) subviews { return [[subviews copy] autorelease]; }
- (NSArray *) layoutGuides { return [[guides copy] autorelease]; }
- (NSArray *) _layoutEngineGuides { return privateGuides; }
- (NSArray *) _layoutEngineConstraints { return privateConstraints; }
- (id) superview { return superview; }
- (NSRect) bounds { return NSMakeRect(boundsOrigin.x, boundsOrigin.y, frame.size.width, frame.size.height); }
- (NSRect) frame { return frame; }
- (void) setFrame: (NSRect) f {
    if (NSEqualRects(f, frame)) return;
    frame = f;
    if (!DarlingLayoutIsPlacing(self)) [self changed];
}
- (BOOL) translatesAutoresizingMaskIntoConstraints { return translates; }
- (NSUInteger) autoresizingMask { return mask; }
- (NSEdgeInsets) alignmentRectInsets { return insets; }
- (BOOL) _layoutIsAlone { return alone; }
- (NSEdgeInsets) _layoutMargins { return margins; }
- (BOOL) isWithin: (HView *) v { for (HView *x = self; x; x = x->superview) if (x == v) return YES; return NO; }
- (NSRect) convertRect: (NSRect) r toView: (id) v {
    for (HView *x = self; x != nil && x != v; x = x->superview) {
        if (x->superview && x->flipped != x->superview->flipped) {
            NSRect b = [x bounds];
            r.origin.y = b.size.height - (r.origin.y - b.origin.y) - r.size.height + b.origin.y;
        }
        r.origin.x += x->frame.origin.x - x->boundsOrigin.x; r.origin.y += x->frame.origin.y - x->boundsOrigin.y;
    }
    return r;
}
- (BOOL) _layoutIsFlipped { return flipped; }
- (BOOL) _layoutIsRightToLeft { return rtl; }
- (BOOL) _layoutIsDescendantOf: (id) v { return [self isWithin: v]; }
- (float) _layoutHuggingPriorityForAxis: (NSInteger) a { return hugging[a]; }
- (float) _layoutCompressionPriorityForAxis: (NSInteger) a { return compression[a]; }
- (CGFloat) _layoutFirstBaselineOffsetFromTop { return first; }
- (CGFloat) _layoutLastBaselineOffsetFromBottom { return last; }
- (BOOL) _layoutIgnoresBoundsOrigin { return ignoresOrigin; }
- (NSSize) _intrinsicContentSizeForLayout { return wraps ? [self _intrinsicContentSizeForLayoutWidth: frame.size.width] : intrinsic; }
- (BOOL) _wrapsAtLayoutWidth { return wraps; }
- (BOOL) _layoutSizeChangesSilently { return silentSize; }
- (NSSize) _intrinsicContentSizeForLayoutWidth: (CGFloat) w {
    if (!wraps || w <= 0 || w >= intrinsic.width) return intrinsic;
    return NSMakeSize(w, intrinsic.height * ceil(intrinsic.width / w));
}
- (uint64_t) _intrinsicInvalidatedAt { return invalidatedAt; }
- (void) _solverMovedSubview {}
- (void) _layoutConstraintDidChange: (NSLayoutConstraint *) c { DarlingLayoutViewInputsChanged(); }
- (void) addConstraint: (NSLayoutConstraint *) c {
    if ([constraints indexOfObjectIdenticalTo: c] != NSNotFound) return;
    [constraints addObject: c];
    [c _attachToOwner: self];
    [self changed];
}
- (void) removeConstraint: (NSLayoutConstraint *) c {
    if ([constraints indexOfObjectIdenticalTo: c] == NSNotFound) return;
    [c _detachFromOwner: self];
    [constraints removeObjectIdenticalTo: c];
    [self changed];
}
- (void) add: (HView *) v at: (NSUInteger) i {
    [subviews insertObject: v atIndex: i];
    v->superview = self;
    [v changed];
    [self changed];
}
- (void) leave {
    HView *s = superview;
    if (!s) return;
    for (HView *x = s; x; x = x->superview) {
        NSArray *copy = [NSArray arrayWithArray: x->constraints];
        for (NSLayoutConstraint *c in copy) {
            id items[4]; NSUInteger n = [c _getItems: items];
            for (NSUInteger i = 0; i < n; i++) {
                id it = items[i];
                HView *v = [it isKindOfClass: [HGuide class]] ? ((HGuide *)it)->owner : (HView *)it;
                if (v && [v isWithin: self]) { [x removeConstraint: c]; break; }
            }
        }
    }
    superview = nil;
    [s->subviews removeObjectIdenticalTo: self];
    [s changed];
}
@end

// One whose edges are those of its content for what is inside (UIScrollView). The other views do not have the method.
@interface HScroll : HView
@end
@implementation HScroll
- (id) _layoutItemForAttribute: (NSInteger) a inConstraintWithItem: (id) other {
    if (content == nil || other == nil || other == self) return self;
    HView *v = [other isKindOfClass: [HGuide class]] ? ((HGuide *)other)->owner : (HView *)other;
    return v != self && [v isWithin: self] ? (id)content : (id)self;
}
@end
