/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#include <math.h>
#import <AppKit/NSLayoutConstraint.h>
#import <AppKit/NSLayoutAnchor.h>
#import "NSLayoutConstraintInternal.h"
#import "DarlingLayoutEngine.h"
#import "DarlingLayoutItem.h"
#import <Foundation/NSArray.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSException.h>
#import <Foundation/NSValue.h>

@class NSView;

@interface NSObject (NSLayoutItem)
- (NSView *) superview;
- (NSView *) owningView;
- (void) addConstraint: (NSLayoutConstraint *) constraint;
- (void) removeConstraint: (NSLayoutConstraint *) constraint;
@end

// The container that holds an item: a view's superview, or a layout guide's
// owning view. CoreAutoLayout sits below AppKit, so the items are asked through
// the selectors of the layout-item protocol instead of through AppKit's classes.
static id _NSLayoutItemParent(id item)
{
    if ([item respondsToSelector:@selector(superview)])
        return [item superview];
    if ([item respondsToSelector:@selector(owningView)])
        return [item owningView];
    return nil;
}

static CGFloat _NSLayoutStandardSpacing(id first, id second);

static BOOL _NSLayoutItemIsWithin(id item, id container)
{
    for (; item != nil; item = _NSLayoutItemParent(item)) {
        if (item == container)
            return YES;
    }
    return NO;
}

// A layout item is a view or a layout guide; the factories take no other kind of object. CoreAutoLayout sits
// below AppKit, so the two kinds are told by the selectors that place an item in a view hierarchy.
static BOOL _NSLayoutItemIsLegal(id item)
{
    return [item respondsToSelector:@selector(superview)] || [item respondsToSelector:@selector(owningView)];
}

// QUIRK: a constant further from zero than the limit becomes the limit, which is logged once, and one that is infinite or
// not a number raises NSInternalInconsistencyException. Not documented.
// Evidence: black-box observation on macOS 26.7.3 (tier 2). Test: tests/appkit-layout-huge-sizes.m
static CGFloat _NSLayoutLegalConstant(CGFloat constant)
{
    static BOOL logged;

    if (isnan(constant) || isinf(constant))
        [NSException raise:NSInternalInconsistencyException format:@"%g is no constant of a layout constraint", (double)constant];
    if (constant >= -DarlingLayoutConstantLimit && constant <= DarlingLayoutConstantLimit)
        return constant;
    if (!logged) {
        logged = YES;
        NSLog(@"The constant %g of a layout constraint is beyond the limit; %g is used in its place. This is logged once.",
              (double)constant, constant < 0 ? -DarlingLayoutConstantLimit : DarlingLayoutConstantLimit);
    }
    return constant < 0 ? -DarlingLayoutConstantLimit : DarlingLayoutConstantLimit;
}

// A model of a layout constraint: it stores and archives the constraint's description.
// AppKit owns the installed constraint and applies its layout equations.
@implementation NSLayoutConstraint

+ (instancetype)constraintWithItem:(id)view1
                         attribute:(NSLayoutAttribute)attr1
                         relatedBy:(NSLayoutRelation)relation
                            toItem:(id)view2
                         attribute:(NSLayoutAttribute)attr2
                        multiplier:(CGFloat)multiplier
                          constant:(CGFloat)c
{
    // QUIRK: an item that is nil (first item only) or is neither a view nor a layout guide raises
    // NSInvalidArgumentException when the constraint is made. Not documented beyond "views and layout guides".
    // Evidence: black-box observation on macOS 26.7.3 (tier 2).
    // Test: tests/appkit-layout-constraint-legal-items.m
    if (!_NSLayoutItemIsLegal(view1) || (view2 != nil && !_NSLayoutItemIsLegal(view2)))
        [NSException raise:NSInvalidArgumentException
                    format:@"A layout constraint relates views and layout guides; %@ is neither", !_NSLayoutItemIsLegal(view1) ? view1 : view2];

    return [[[self alloc] _initWithItem:view1 attribute:attr1 relatedBy:relation toItem:view2 attribute:attr2
                             multiplier:multiplier constant:c solverItem:nil solverAttribute:NSLayoutAttributeNotAnAttribute] autorelease];
}

+ (void)activateConstraints:(NSArray *)constraints
{
    for (NSLayoutConstraint *constraint in constraints)
        [constraint setActive:YES];
}

+ (void)deactivateConstraints:(NSArray *)constraints
{
    for (NSLayoutConstraint *constraint in constraints)
        [constraint setActive:NO];
}

- (instancetype)init
{
    if ((self = [super init])) {
        NS_EXTRA(NSLayoutConstraint, self)->_multiplier = 1;
        NS_EXTRA(NSLayoutConstraint, self)->_priority = NSLayoutPriorityRequired;
        NS_EXTRA(NSLayoutConstraint, self)->_tierWeight = 1.0;
        NS_EXTRA(NSLayoutConstraint, self)->_layoutRevision = DarlingLayoutNextStamp();
    }
    return self;
}

- (instancetype)_initWithItem:(id)item
                    attribute:(NSLayoutAttribute)attribute
                    relatedBy:(NSLayoutRelation)relation
                       toItem:(id)secondItem
                    attribute:(NSLayoutAttribute)secondAttribute
                   multiplier:(CGFloat)multiplier
                     constant:(CGFloat)constant
                   solverItem:(id)solverItem
              solverAttribute:(NSLayoutAttribute)solverAttribute
{
    if ((self = [self init])) {
        NS_EXTRA(NSLayoutConstraint, self)->_firstItem = item;
        NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute = attribute;
        NS_EXTRA(NSLayoutConstraint, self)->_relation = relation;
        NS_EXTRA(NSLayoutConstraint, self)->_secondItem = secondItem;
        NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute = secondAttribute;
        NS_EXTRA(NSLayoutConstraint, self)->_multiplier = multiplier;
        NS_EXTRA(NSLayoutConstraint, self)->_constant = _NSLayoutLegalConstant(constant);
        // Retained, unlike the public items: the private item is often the constraint's only link to it. An
        // NSLayoutGuide holds no constraints (AppKit/include/AppKit/NSLayoutGuide.h:27-32). A solver item must never
        // be a view that could own the constraint, or the view and the constraint retain each other.
        NS_EXTRA(NSLayoutConstraint, self)->_solverItem = [solverItem retain];
        NS_EXTRA(NSLayoutConstraint, self)->_solverAttribute = solverAttribute;
    }
    return self;
}

- (instancetype)_initWithAnchor:(NSLayoutAnchor *)anchor
                      relatedBy:(NSLayoutRelation)relation
                       toAnchor:(NSLayoutAnchor *)secondAnchor
                     multiplier:(CGFloat)multiplier
                       constant:(CGFloat)constant
{
    if ((self = [self _initWithItem:[anchor item] attribute:[anchor attribute] relatedBy:relation
                             toItem:[secondAnchor item] attribute:[secondAnchor attribute]
                         multiplier:multiplier constant:constant
                         solverItem:nil solverAttribute:NSLayoutAttributeNotAnAttribute])) {
        if ([anchor _distanceStart] != nil)
            NS_EXTRA(NSLayoutConstraint, self)->_firstDistance = [anchor retain];
        if ([secondAnchor _distanceStart] != nil)
            NS_EXTRA(NSLayoutConstraint, self)->_secondDistance = [secondAnchor retain];
    }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    if (![coder allowsKeyedCoding]) {
        [self release];
        return nil;
    }

    if ((self = [self init])) {
        // Items are views or layout guides owned by the view hierarchy; don't retain them.
        NS_EXTRA(NSLayoutConstraint, self)->_firstItem = [coder decodeObjectForKey:@"NSFirstItem"];
        NS_EXTRA(NSLayoutConstraint, self)->_secondItem = [coder decodeObjectForKey:@"NSSecondItem"];

        NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute = [coder containsValueForKey:@"NSFirstAttributeV2"]
            ? [coder decodeIntegerForKey:@"NSFirstAttributeV2"]
            : [coder decodeIntegerForKey:@"NSFirstAttribute"];
        NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute = [coder containsValueForKey:@"NSSecondAttributeV2"]
            ? [coder decodeIntegerForKey:@"NSSecondAttributeV2"]
            : [coder decodeIntegerForKey:@"NSSecondAttribute"];
        if (NS_EXTRA(NSLayoutConstraint, self)->_secondItem == nil)
            NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute = NSLayoutAttributeNotAnAttribute;

        NS_EXTRA(NSLayoutConstraint, self)->_relation = [coder containsValueForKey:@"NSRelation"]
            ? [coder decodeIntegerForKey:@"NSRelation"]
            : NSLayoutRelationEqual;

        if ([coder containsValueForKey:@"NSMultiplier"])
            NS_EXTRA(NSLayoutConstraint, self)->_multiplier = [coder decodeDoubleForKey:@"NSMultiplier"];

        NS_EXTRA(NSLayoutConstraint, self)->_symbolicConstant = [[coder decodeObjectForKey:@"NSSymbolicConstant"] retain];
        // A standard space (the "-" of the visual format language, Interface Builder's "standard"
        // spacing) is archived by name, without a constant, and is the standard space even when
        // the archive has a constant (observed on macOS 10.14.4 and 26.7.3).
        if ([NS_EXTRA(NSLayoutConstraint, self)->_symbolicConstant isEqualToString:@"NSSpace"])
            NS_EXTRA(NSLayoutConstraint, self)->_constant = _NSLayoutStandardSpacing(NS_EXTRA(NSLayoutConstraint, self)->_firstItem,
                                                                                     NS_EXTRA(NSLayoutConstraint, self)->_secondItem);
        else if ([coder containsValueForKey:@"NSConstantV2"])
            NS_EXTRA(NSLayoutConstraint, self)->_constant = [coder decodeDoubleForKey:@"NSConstantV2"];
        else if ([coder containsValueForKey:@"NSConstant"])
            NS_EXTRA(NSLayoutConstraint, self)->_constant = [coder decodeDoubleForKey:@"NSConstant"];

        if ([coder containsValueForKey:@"NSPriority"])
            NS_EXTRA(NSLayoutConstraint, self)->_priority = [coder decodeFloatForKey:@"NSPriority"];

        NS_EXTRA(NSLayoutConstraint, self)->_identifier = [[coder decodeObjectForKey:@"NSLayoutIdentifier"] retain];
        NS_EXTRA(NSLayoutConstraint, self)->_shouldBeArchived = [coder decodeBoolForKey:@"NSShouldBeArchived"];
        NS_EXTRA(NSLayoutConstraint, self)->_active = YES;
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder
{
    if (![coder allowsKeyedCoding])
        return;

    [coder encodeConditionalObject:NS_EXTRA(NSLayoutConstraint, self)->_firstItem forKey:@"NSFirstItem"];
    [coder encodeInteger:NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute forKey:@"NSFirstAttribute"];
    [coder encodeInteger:NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute forKey:@"NSFirstAttributeV2"];
    if (NS_EXTRA(NSLayoutConstraint, self)->_relation != NSLayoutRelationEqual)
        [coder encodeInteger:NS_EXTRA(NSLayoutConstraint, self)->_relation forKey:@"NSRelation"];
    if (NS_EXTRA(NSLayoutConstraint, self)->_secondItem != nil) {
        [coder encodeConditionalObject:NS_EXTRA(NSLayoutConstraint, self)->_secondItem forKey:@"NSSecondItem"];
        [coder encodeInteger:NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute forKey:@"NSSecondAttribute"];
        [coder encodeInteger:NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute forKey:@"NSSecondAttributeV2"];
    }
    if (NS_EXTRA(NSLayoutConstraint, self)->_multiplier != 1)
        [coder encodeDouble:NS_EXTRA(NSLayoutConstraint, self)->_multiplier forKey:@"NSMultiplier"];
    if (NS_EXTRA(NSLayoutConstraint, self)->_constant != 0) {
        [coder encodeDouble:NS_EXTRA(NSLayoutConstraint, self)->_constant forKey:@"NSConstant"];
        [coder encodeDouble:NS_EXTRA(NSLayoutConstraint, self)->_constant forKey:@"NSConstantV2"];
    }
    if (NS_EXTRA(NSLayoutConstraint, self)->_priority != NSLayoutPriorityRequired)
        [coder encodeFloat:NS_EXTRA(NSLayoutConstraint, self)->_priority forKey:@"NSPriority"];
    if (NS_EXTRA(NSLayoutConstraint, self)->_symbolicConstant)
        [coder encodeObject:NS_EXTRA(NSLayoutConstraint, self)->_symbolicConstant forKey:@"NSSymbolicConstant"];
    if (NS_EXTRA(NSLayoutConstraint, self)->_identifier)
        [coder encodeObject:NS_EXTRA(NSLayoutConstraint, self)->_identifier forKey:@"NSLayoutIdentifier"];
    [coder encodeBool:NS_EXTRA(NSLayoutConstraint, self)->_shouldBeArchived forKey:@"NSShouldBeArchived"];
}

- (void)dealloc
{
    [NS_EXTRA(NSLayoutConstraint, self)->_solverItem release];
    [NS_EXTRA(NSLayoutConstraint, self)->_firstDistance release];
    [NS_EXTRA(NSLayoutConstraint, self)->_secondDistance release];
    [NS_EXTRA(NSLayoutConstraint, self)->_identifier release];
    [NS_EXTRA(NSLayoutConstraint, self)->_symbolicConstant release];
    NS_EXTRA_FREE(NSLayoutConstraint, self);
    [super dealloc];
}

- (id)firstItem { return NS_EXTRA(NSLayoutConstraint, self)->_firstItem; }
- (id)secondItem { return NS_EXTRA(NSLayoutConstraint, self)->_secondItem; }
- (NSLayoutAttribute)firstAttribute { return NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute; }
- (NSLayoutAttribute)secondAttribute { return NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute; }
static NSLayoutAnchor *anchorFor(id item, NSLayoutAttribute attribute)
{
    Class cls;
    switch ((NSInteger)attribute) {
        case NSLayoutAttributeWidth:
        case NSLayoutAttributeHeight:
            cls = [NSLayoutDimension class];
            break;
        case NSLayoutAttributeTop:
        case NSLayoutAttributeBottom:
        case NSLayoutAttributeCenterY:
        case NSLayoutAttributeLastBaseline:
        case NSLayoutAttributeFirstBaseline:
            cls = [NSLayoutYAxisAnchor class];
            break;
        default:
            cls = [NSLayoutXAxisAnchor class];
            break;
    }
    return item == nil ? nil : [[[cls alloc] initWithItem:item attribute:attribute] autorelease];
}

- (NSLayoutAnchor *)firstAnchor { return [self _firstDistance] ?: anchorFor([self firstItem], [self firstAttribute]); }
- (NSLayoutAnchor *)secondAnchor { return [self _secondDistance] ?: anchorFor([self secondItem], [self secondAttribute]); }

- (NSLayoutAnchor *)_firstDistance { return NS_EXTRA(NSLayoutConstraint, self)->_firstDistance; }
- (NSLayoutAnchor *)_secondDistance { return NS_EXTRA(NSLayoutConstraint, self)->_secondDistance; }

- (NSUInteger)_getItems:(id *)items
{
    NSLayoutAnchor *first = [self _firstDistance], *second = [self _secondDistance];
    NSUInteger count = 0;

    items[count++] = first ? [[first _distanceStart] item] : [self firstItem];
    if (first)
        items[count++] = [[first _distanceEnd] item];
    items[count++] = second ? [[second _distanceStart] item] : [self secondItem];
    if (second)
        items[count++] = [[second _distanceEnd] item];
    return count;
}

- (id)_solverItem
{
    return NS_EXTRA(NSLayoutConstraint, self)->_solverItem ?: NS_EXTRA(NSLayoutConstraint, self)->_firstItem;
}

- (NSLayoutAttribute)_solverAttribute
{
    return NS_EXTRA(NSLayoutConstraint, self)->_solverItem ? NS_EXTRA(NSLayoutConstraint, self)->_solverAttribute
                                                           : NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute;
}

- (NSLayoutRelation)relation { return NS_EXTRA(NSLayoutConstraint, self)->_relation; }
- (CGFloat)multiplier { return NS_EXTRA(NSLayoutConstraint, self)->_multiplier; }

// An installed constraint tells its owner when its constant or priority changes, so the owner's
// layout is updated without the owner having to compare the constraints it holds.
static void constraintDidChange(id owner, NSLayoutConstraint *self)
{
    if (owner != nil && [owner respondsToSelector:@selector(_layoutConstraintDidChange:)])
        [owner _layoutConstraintDidChange:self];
}

- (CGFloat)constant { return NS_EXTRA(NSLayoutConstraint, self)->_constant; }
- (void)setConstant:(CGFloat)constant
{
    constant = _NSLayoutLegalConstant(constant);
    if (NS_EXTRA(NSLayoutConstraint, self)->_constant == constant)
        return;
    NS_EXTRA(NSLayoutConstraint, self)->_constant = constant;
    NS_EXTRA(NSLayoutConstraint, self)->_layoutRevision = DarlingLayoutNextStamp();
    constraintDidChange(NS_EXTRA(NSLayoutConstraint, self)->_owner, self);
}

- (NSLayoutPriority)priority { return NS_EXTRA(NSLayoutConstraint, self)->_priority; }
- (void)setPriority:(NSLayoutPriority)priority
{
    if (!(priority > 0.0f && priority <= NSLayoutPriorityRequired)) {
        [NSException raise: NSInternalInconsistencyException
                    format: @"Constraint priority must be in (0, 1000], got %g",
                            (double) priority];
    }
    if (NS_EXTRA(NSLayoutConstraint, self)->_priority == priority)
        return;
    NS_EXTRA(NSLayoutConstraint, self)->_priority = priority;
    NS_EXTRA(NSLayoutConstraint, self)->_layoutRevision = DarlingLayoutNextStamp();
    constraintDidChange(NS_EXTRA(NSLayoutConstraint, self)->_owner, self);
}

- (double)_tierWeight { return NS_EXTRA(NSLayoutConstraint, self)->_tierWeight; }
- (void)_setTierWeight:(double)weight
{
    if (!(weight > 0.0))
        [NSException raise:NSInternalInconsistencyException format:@"Constraint weight must be positive, got %g", weight];
    if (NS_EXTRA(NSLayoutConstraint, self)->_tierWeight == weight)
        return;
    NS_EXTRA(NSLayoutConstraint, self)->_tierWeight = weight;
    NS_EXTRA(NSLayoutConstraint, self)->_layoutRevision = DarlingLayoutNextStamp();
    constraintDidChange(NS_EXTRA(NSLayoutConstraint, self)->_owner, self);
}

- (uint64_t)_layoutRevision { return NS_EXTRA(NSLayoutConstraint, self)->_layoutRevision; }

static void setActive(NSLayoutConstraint *self, BOOL active)
{
    NS_EXTRA(NSLayoutConstraint, self)->_active = active;
    NS_EXTRA(NSLayoutConstraint, self)->_layoutRevision = DarlingLayoutNextStamp();
}

- (NSString *)identifier { return NS_EXTRA(NSLayoutConstraint, self)->_identifier; }
- (void)setIdentifier:(NSString *)identifier
{
    NSString *copy = [identifier copy];
    [NS_EXTRA(NSLayoutConstraint, self)->_identifier release];
    NS_EXTRA(NSLayoutConstraint, self)->_identifier = copy;
}

- (BOOL)isActive { return NS_EXTRA(NSLayoutConstraint, self)->_active; }

// Activation installs the constraint on the closest common ancestor of its
// items, two or with distances up to four (the first item itself for a one-item constraint; the solved first item,
// which a view's private constraint has in place of a nil one) and raises if the
// items are not in one hierarchy (NSGenericException). The view's -addConstraint: links the
// constraint back through -_attachToOwner:.
- (void)setActive:(BOOL)active
{
    if (!active) {
        id owner = NS_EXTRA(NSLayoutConstraint, self)->_owner;
        // A constraint its owner holds privately is not in the owner's -constraints, so -removeConstraint: would
        // leave it owned; it is detached instead and remembers the owner to be attached to again. Only the owner's
        // public list is asked: NSView -dealloc deactivates that list after a subclass has released its own state.
        if (owner != nil && ![[owner constraints] containsObject:self]) {
            [self _detachFromOwner:owner];
            NS_EXTRA(NSLayoutConstraint, self)->_privateOwner = owner;
            constraintDidChange(owner, self);
        } else if (owner != nil)
            [owner removeConstraint:self];
        setActive(self, NO);
        return;
    }
    if (NS_EXTRA(NSLayoutConstraint, self)->_active && NS_EXTRA(NSLayoutConstraint, self)->_owner != nil)
        return;
    id privateOwner = NS_EXTRA(NSLayoutConstraint, self)->_privateOwner;
    if (privateOwner != nil) {
        [self _attachToOwner:privateOwner];
        constraintDidChange(privateOwner, self);
        return;
    }

    // QUIRK: an unknown attribute raises at activation, not when the constraint is
    // made, with NSInternalInconsistencyException. Not documented. Evidence:
    // black-box observation on macOS 26.7.3 (tier 2). Test: uikit_layout_margins.m
    NSLayoutAttribute attributes[] = {[self firstAttribute], [self secondAttribute]};
    for (int i = 0; i < 2; i++)
        if (attributes[i] < NSLayoutAttributeNotAnAttribute || attributes[i] > DarlingLayoutAttributeCenterYWithinMargins)
            [NSException raise:NSInternalInconsistencyException
                        format:@"Unknown layout attribute %ld: %@", (long)attributes[i], self];

    id items[4];
    NSUInteger count = [self _getItems:items];
    id owner = NS_EXTRA(NSLayoutConstraint, self)->_solverItem ?: items[0];
    for (NSUInteger i = 1; i < count; i++)
        while (items[i] != nil && owner != nil && !_NSLayoutItemIsWithin(items[i], owner))
            owner = _NSLayoutItemParent(owner);
    // A layout guide holds no constraints itself: they live on the view that owns it.
    while (owner != nil && ![owner respondsToSelector:@selector(addConstraint:)])
        owner = _NSLayoutItemParent(owner);
    // QUIRK: the exception is NSGenericException, not NSInvalidArgumentException,
    // and the constraint stays inactive. Not documented. Evidence: black-box
    // observation on macOS 26.7.3 (tier 2), MAC-EVIDENCE MC26.3.
    // Test: appkit-layout-constraint-model.m (no common ancestor raises NSGenericException)
    if (![owner respondsToSelector:@selector(addConstraint:)])
        [NSException raise:NSGenericException
                    format:@"The items of a layout constraint must share a common ancestor view: %@", self];
    [owner addConstraint:self];
}

- (void)_attachToOwner:(id)owner
{
    if (NS_EXTRA(NSLayoutConstraint, self)->_owner != nil && NS_EXTRA(NSLayoutConstraint, self)->_owner != owner)
        [NS_EXTRA(NSLayoutConstraint, self)->_owner removeConstraint:self];
    NS_EXTRA(NSLayoutConstraint, self)->_owner = owner;
    NS_EXTRA(NSLayoutConstraint, self)->_privateOwner = nil;
    setActive(self, YES);
}

- (void)_detachFromOwner:(id)owner
{
    if (NS_EXTRA(NSLayoutConstraint, self)->_owner == owner) {
        NS_EXTRA(NSLayoutConstraint, self)->_owner = nil;
        setActive(self, NO);
    }
    if (NS_EXTRA(NSLayoutConstraint, self)->_privateOwner == owner)
        NS_EXTRA(NSLayoutConstraint, self)->_privateOwner = nil;
}

- (BOOL)shouldBeArchived { return NS_EXTRA(NSLayoutConstraint, self)->_shouldBeArchived; }
- (void)setShouldBeArchived:(BOOL)shouldBeArchived { NS_EXTRA(NSLayoutConstraint, self)->_shouldBeArchived = shouldBeArchived; }

- (NSString *)description
{
    static const char *const relations[] = { "<=", "==", ">=" };
    const char *relation = (NS_EXTRA(NSLayoutConstraint, self)->_relation >= -1 && NS_EXTRA(NSLayoutConstraint, self)->_relation <= 1) ? relations[NS_EXTRA(NSLayoutConstraint, self)->_relation + 1] : "?";
    return [NSString stringWithFormat:@"<%@ %p %@.%ld %s %@.%ld * %g + %g @%g>", [self class], self,
            [NS_EXTRA(NSLayoutConstraint, self)->_firstItem class], (long)NS_EXTRA(NSLayoutConstraint, self)->_firstAttribute, relation, [NS_EXTRA(NSLayoutConstraint, self)->_secondItem class], (long)NS_EXTRA(NSLayoutConstraint, self)->_secondAttribute,
            NS_EXTRA(NSLayoutConstraint, self)->_multiplier, NS_EXTRA(NSLayoutConstraint, self)->_constant, NS_EXTRA(NSLayoutConstraint, self)->_priority];
}

- (instancetype)animator
{
    return self;
}

- (NSDictionary *)animations
{
    return [NSDictionary dictionary];
}

- (void)setAnimations:(NSDictionary *)animations
{
    (void)animations;
}

- (id)animationForKey:(NSString *)key
{
    (void)key;
    return nil;
}

+ (id)defaultAnimationForKey:(NSString *)key
{
    (void)key;
    return nil;
}

@end

// "-" between two views, and between a view and its superview's edge.
static const CGFloat VFLStandardSiblingSpacing = 8;
static const CGFloat VFLStandardSuperviewSpacing = 20;

// The standard space between two items: to the edge of the item's container, or between siblings.
static CGFloat _NSLayoutStandardSpacing(id first, id second)
{
    if (second != nil && (_NSLayoutItemParent(first) == second || _NSLayoutItemParent(second) == first))
        return VFLStandardSuperviewSpacing;
    return VFLStandardSiblingSpacing;
}

typedef struct {
    NSString *format;
    NSUInteger position;
    NSUInteger length;
    NSDictionary *metrics;
    NSDictionary *views;
} VFLParser;

typedef struct {
    NSLayoutRelation relation;
    CGFloat constant;
    id view;
    NSLayoutPriority priority;
    BOOL standard; // a bare "-"
} VFLPredicate;

static void vflFail(VFLParser *p, NSString *reason) {
    [NSException raise: NSInvalidArgumentException
                format: @"Unable to parse constraint format: %@ at index %lu of \"%@\"",
                        reason, (unsigned long) p->position, p->format];
}

static unichar vflPeek(VFLParser *p) {
    while (p->position < p->length &&
           [p->format characterAtIndex: p->position] == ' ')
        p->position++;
    return p->position < p->length ? [p->format characterAtIndex: p->position] : 0;
}

static void vflExpect(VFLParser *p, unichar c) {
    if (vflPeek(p) != c)
        vflFail(p, [NSString stringWithFormat: @"expected '%C'", c]);
    p->position++;
}

static BOOL vflIsNameStart(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}

static NSString *vflName(VFLParser *p) {
    if (!vflIsNameStart(vflPeek(p)))
        vflFail(p, @"expected a name");
    NSUInteger start = p->position;
    while (p->position < p->length) {
        unichar c = [p->format characterAtIndex: p->position];
        if (!vflIsNameStart(c) && !(c >= '0' && c <= '9'))
            break;
        p->position++;
    }
    return [p->format substringWithRange: NSMakeRange(start, p->position - start)];
}

// A number (signed only inside parentheses or after a relation, where '-'
// can't be a connection), a metric name or, when allowView, a view name.
static CGFloat vflValue(VFLParser *p, BOOL allowSign, BOOL allowView, id *view) {
    unichar c = vflPeek(p);
    if (vflIsNameStart(c)) {
        NSString *name = vflName(p);
        id metric = [p->metrics objectForKey: name];
        if (metric != nil)
            return [metric doubleValue];
        id namedView = allowView ? [p->views objectForKey: name] : nil;
        if (namedView == nil)
            vflFail(p, [NSString stringWithFormat: @"unknown metric or view \"%@\"", name]);
        *view = namedView;
        return 0;
    }
    NSUInteger start = p->position;
    if (allowSign && (c == '-' || c == '+'))
        p->position++;
    BOOL digits = NO;
    while (p->position < p->length) {
        c = [p->format characterAtIndex: p->position];
        if (c >= '0' && c <= '9')
            digits = YES;
        else if (c != '.')
            break;
        p->position++;
    }
    if (!digits)
        vflFail(p, @"expected a number or a metric");
    return [[p->format substringWithRange: NSMakeRange(start, p->position - start)] doubleValue];
}

// "(pred, pred)" or, without parentheses, a single number or metric with an
// optional relation and "@priority". allowView marks the list inside a view's
// brackets, where predicates may name views.
static void vflPredicates(VFLParser *p, BOOL allowView, NSMutableData *out) {
    BOOL parens = vflPeek(p) == '(';
    if (parens)
        p->position++;
    for (;;) {
        VFLPredicate pred = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
        unichar r = vflPeek(p);
        // QUIRK: one relation may also precede a spacing without parentheses, as in
        // "->=8-", and then the value may be signed; the documented grammar has
        // relations only inside parentheses. Lists still need them. Evidence:
        // black-box observation through the public API on macOS 26.7.3 and 10.14.4
        // (tier 2). Test: appkit-visual-format.m (bare relation).
        BOOL related = r == '=' || r == '<' || r == '>';
        if (related) {
            if (p->position + 1 >= p->length ||
                [p->format characterAtIndex: p->position + 1] != '=')
                vflFail(p, @"expected ==, <= or >=");
            if (r == '<')
                pred.relation = NSLayoutRelationLessThanOrEqual;
            else if (r == '>')
                pred.relation = NSLayoutRelationGreaterThanOrEqual;
            p->position += 2;
        }
        pred.constant = vflValue(p, parens || related, allowView && parens, &pred.view);
        // QUIRK: a priority may follow a spacing without parentheses, although the
        // documented grammar has it only inside them. Evidence: black-box
        // observation through the public API on macOS 26.7.3 and 10.14.4 (tier 2).
        // Test: appkit-visual-format.m (bare priority).
        if (vflPeek(p) == '@') {
            id unused = nil;
            p->position++;
            pred.priority = vflValue(p, NO, NO, &unused);
            // A format reports a priority out of range itself, not as
            // -setPriority: does.
            if (!(pred.priority > 0 && pred.priority <= NSLayoutPriorityRequired))
                vflFail(p, @"expected a priority above 0 and up to 1000");
        }
        [out appendBytes: &pred length: sizeof(pred)];
        if (!parens || vflPeek(p) != ',')
            break;
        p->position++;
    }
    if (parens)
        vflExpect(p, ')');
}

// The spacing before the next view or edge: flush (none), standard ("-") or
// "-predicates-". Returns NO for a flush connection. afterEdge marks a
// connection that follows a leading '|'.
static BOOL vflConnection(VFLParser *p, BOOL afterEdge, NSMutableData *out) {
    [out setLength: 0];
    VFLPredicate pred = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
    if (vflPeek(p) != '-') {
        [out appendBytes: &pred length: sizeof(pred)];
        return NO;
    }
    p->position++;
    unichar c = vflPeek(p);
    if (c == '[' || c == '|' || c == 0) {
        pred.constant = (afterEdge || c == '|') ? VFLStandardSuperviewSpacing
                                                : VFLStandardSiblingSpacing;
        pred.standard = YES;
        [out appendBytes: &pred length: sizeof(pred)];
        return YES;
    }
    vflPredicates(p, NO, out);
    vflExpect(p, '-');
    return YES;
}

static void vflAdd(NSMutableArray *result, id item1, NSLayoutAttribute attr1,
                   const VFLPredicate *pred, id item2, NSLayoutAttribute attr2)
{
    NSLayoutConstraint *constraint =
            [NSLayoutConstraint constraintWithItem: item1
                                         attribute: attr1
                                         relatedBy: pred->relation
                                            toItem: item2
                                         attribute: attr2
                                        multiplier: 1
                                          constant: pred->constant];
    [constraint setPriority: pred->priority];
    [result addObject: constraint];
}

// One constraint per predicate that "later" is its spacing past "earlier" in
// reading order. Right to left, reading order runs against the x axis, so the
// items swap to keep the spacing positive.
static void vflAddSpacing(NSMutableArray *result, NSData *predicates, BOOL reversed,
                          id later, NSLayoutAttribute laterAttribute,
                          id earlier, NSLayoutAttribute earlierAttribute)
{
    const VFLPredicate *preds = [predicates bytes];
    for (NSUInteger i = 0; i < [predicates length] / sizeof(VFLPredicate); i++) {
        if (reversed)
            vflAdd(result, earlier, earlierAttribute, &preds[i], later, laterAttribute);
        else
            vflAdd(result, later, laterAttribute, &preds[i], earlier, earlierAttribute);
    }
}

// The standard space to a superview that has layout margins (a UIView) is its
// margin: the constraint takes the superview's margin attribute and no constant,
// as observed on macOS 26.7.3.
static void vflAddSuperviewSpacing(NSMutableArray *result, NSData *predicates, BOOL reversed,
                                   id later, NSLayoutAttribute laterAttribute,
                                   id earlier, NSLayoutAttribute earlierAttribute, id superview)
{
    const VFLPredicate *preds = [predicates bytes];
    if ([predicates length] != sizeof(VFLPredicate) || !preds->standard ||
        ![superview respondsToSelector:@selector(_layoutMargins)]) {
        vflAddSpacing(result, predicates, reversed, later, laterAttribute, earlier, earlierAttribute);
        return;
    }
    // The margin attributes follow Left ... Trailing in the same order.
    NSLayoutAttribute toMargin = DarlingLayoutAttributeLeftMargin - NSLayoutAttributeLeft;
    if (later == superview)
        laterAttribute += toMargin;
    else
        earlierAttribute += toMargin;
    VFLPredicate flush = *preds;
    flush.constant = 0;
    vflAddSpacing(result, [NSData dataWithBytes:&flush length:sizeof(flush)], reversed, later,
                  laterAttribute, earlier, earlierAttribute);
}

@implementation NSLayoutConstraint (NSVisualFormat)

+ (NSArray *) constraintsWithVisualFormat: (NSString *) format
                                  options: (NSLayoutFormatOptions) options
                                  metrics: (NSDictionary *) metrics
                                    views: (NSDictionary *) views
{
    VFLParser p = {format, 0, [format length], metrics, views};
    NSMutableArray *result = [NSMutableArray array];
    NSMutableArray *orderedViews = [NSMutableArray array];
    NSMutableData *connection = [NSMutableData data];
    NSMutableData *sizes = [NSMutableData data];

    BOOL vertical = NO;
    if (vflPeek(&p) == 'V' || vflPeek(&p) == 'H') {
        vertical = [format characterAtIndex: p.position] == 'V';
        p.position++;
        vflExpect(&p, ':');
    }
    NSLayoutAttribute leading = NSLayoutAttributeLeading;
    NSLayoutAttribute trailing = NSLayoutAttributeTrailing;
    NSLayoutAttribute size = NSLayoutAttributeWidth;
    BOOL reversed = NO;
    if (vertical) {
        leading = NSLayoutAttributeTop;
        trailing = NSLayoutAttributeBottom;
        size = NSLayoutAttributeHeight;
    } else if ((options & NSLayoutFormatDirectionMask) == NSLayoutFormatDirectionLeftToRight) {
        leading = NSLayoutAttributeLeft;
        trailing = NSLayoutAttributeRight;
    } else if ((options & NSLayoutFormatDirectionMask) == NSLayoutFormatDirectionRightToLeft) {
        leading = NSLayoutAttributeRight;
        trailing = NSLayoutAttributeLeft;
        reversed = YES;
    }

    BOOL fromSuperview = vflPeek(&p) == '|';
    if (fromSuperview) {
        p.position++;
        vflConnection(&p, YES, connection);
    }

    for (;;) {
        vflExpect(&p, '[');
        NSString *name = vflName(&p);
        id view = [views objectForKey: name];
        if (view == nil)
            vflFail(&p, [NSString stringWithFormat: @"unknown view \"%@\"", name]);
        [sizes setLength: 0];
        if (vflPeek(&p) == '(')
            vflPredicates(&p, YES, sizes);
        vflExpect(&p, ']');

        id previous = [orderedViews lastObject];
        if (previous != nil) {
            vflAddSpacing(result, connection, reversed, view, leading, previous, trailing);
        } else if (fromSuperview) {
            id superview = [view superview];
            if (superview == nil)
                vflFail(&p, @"'|' needs a view with a superview");
            vflAddSuperviewSpacing(result, connection, reversed, view, leading, superview, leading, superview);
        }
        [orderedViews addObject: view];

        // QUIRK: a view's spacing constraint precedes its size constraints in the
        // result (a.leading, a.width, b.leading, super.trailing for
        // "H:|-10-[a(50)]-8-[b]-12-|"). The order is not documented. Evidence:
        // black-box observation on macOS 26.7.3 (tier 2), MAC-EVIDENCE MC26.9,
        // probe mac-probes/v264-vfl-selection.m. Test: appkit-visual-format.m
        // (visual format constraint order).
        const VFLPredicate *preds = [sizes bytes];
        for (NSUInteger i = 0; i < [sizes length] / sizeof(VFLPredicate); i++)
            vflAdd(result, view, size, &preds[i], preds[i].view,
                   preds[i].view ? size : NSLayoutAttributeNotAnAttribute);

        BOOL spaced = vflConnection(&p, NO, connection);
        unichar c = vflPeek(&p);
        if (c == '[')
            continue;
        if (c == '|') {
            id superview = [view superview];
            if (superview == nil)
                vflFail(&p, @"'|' needs a view with a superview");
            p.position++;
            vflAddSuperviewSpacing(result, connection, reversed, superview, trailing, view, trailing, superview);
        } else if (spaced) {
            vflFail(&p, @"expected a view or '|' after a connection");
        }
        break;
    }
    if (vflPeek(&p) != 0)
        vflFail(&p, @"unexpected character");

    NSUInteger alignment = options & NSLayoutFormatAlignmentMask;
    VFLPredicate equal = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
    for (NSLayoutAttribute attribute = NSLayoutAttributeLeft;
         attribute <= NSLayoutAttributeFirstBaseline; attribute++) {
        if (!(alignment & (1 << attribute)))
            continue;
        for (NSUInteger i = 1; i < [orderedViews count]; i++)
            vflAdd(result, [orderedViews objectAtIndex: i], attribute, &equal,
                   [orderedViews objectAtIndex: 0], attribute);
    }
    return result;
}

@end
