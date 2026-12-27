/*
 This file is part of Darling.

 Copyright (C) 2025 Darling Developers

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

#import <AppKit/NSLayoutAnchor.h>
#import <AppKit/NSLayoutConstraint.h>
#import "NSLayoutConstraintInternal.h"

@implementation NSLayoutAnchor

@synthesize item = _item;
@synthesize attribute = _attribute;

- (instancetype) initWithItem: (id) item attribute: (NSInteger) attribute {
    self = [super init];
    if (self) {
        _item = item;
        _attribute = attribute;
    }
    return self;
}

- (NSString *) name {
    return [NSString stringWithFormat: @"%@<%p>.attribute%ld", [_item class], _item, (long) _attribute];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %p %@>", [self class], self, [self name]];
}

- (NSLayoutAnchor *) _distanceStart {
    return nil;
}

- (NSLayoutAnchor *) _distanceEnd {
    return nil;
}

- (NSLayoutConstraint *) _constraintWithRelation: (NSLayoutRelation) relation
                                          anchor: (NSLayoutAnchor *) anchor
                                      multiplier: (CGFloat) multiplier
                                        constant: (CGFloat) c
{
    if (anchor == nil) {
        [NSException raise: NSInvalidArgumentException format: @"%@: nil anchor", NSStringFromSelector(_cmd)];
    }
    if ([self _distanceStart] != nil || [anchor _distanceStart] != nil)
        return [[[NSLayoutConstraint alloc] _initWithAnchor: self
                                                  relatedBy: relation
                                                   toAnchor: anchor
                                                 multiplier: multiplier
                                                   constant: c] autorelease];
    return [NSLayoutConstraint constraintWithItem: _item
                                        attribute: _attribute
                                        relatedBy: relation
                                           toItem: anchor->_item
                                        attribute: anchor->_attribute
                                       multiplier: multiplier
                                         constant: c];
}

- (NSLayoutConstraint *) constraintEqualToAnchor: (NSLayoutAnchor *) anchor {
    return [self _constraintWithRelation: NSLayoutRelationEqual anchor: anchor multiplier: 1 constant: 0];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToAnchor: (NSLayoutAnchor *) anchor {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual anchor: anchor multiplier: 1 constant: 0];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToAnchor: (NSLayoutAnchor *) anchor {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual anchor: anchor multiplier: 1 constant: 0];
}

- (NSLayoutConstraint *) constraintEqualToAnchor: (NSLayoutAnchor *) anchor constant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationEqual anchor: anchor multiplier: 1 constant: c];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToAnchor: (NSLayoutAnchor *) anchor constant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual anchor: anchor multiplier: 1 constant: c];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToAnchor: (NSLayoutAnchor *) anchor constant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual anchor: anchor multiplier: 1 constant: c];
}

@end

// The system spacing between two items, observed as 8 points (systemSpacing anchor constraints of a
// Mac Catalyst process on macOS 27.3).
static const CGFloat systemSpacing = 8;

/* The distance between two anchors of one axis, as a dimension: constraining it
 * to a constant relates the other anchor to this one. It has no item or attribute of its own. */
@interface _NSLayoutOffsetDimension : NSLayoutDimension {
    NSLayoutAnchor *_from, *_to;
}
- (instancetype) initFromAnchor: (NSLayoutAnchor *) from toAnchor: (NSLayoutAnchor *) to;
@end

@implementation _NSLayoutOffsetDimension

- (instancetype) initFromAnchor: (NSLayoutAnchor *) from toAnchor: (NSLayoutAnchor *) to {
    if (to == nil)
        [NSException raise: NSInternalInconsistencyException format: @"%@: a distance needs two anchors", from];
    if ((self = [super initWithItem: nil attribute: NSLayoutAttributeNotAnAttribute])) {
        _from = [from retain];
        _to = [to retain];
    }
    return self;
}

- (void) dealloc {
    [_from release];
    [_to release];
    [super dealloc];
}

- (NSLayoutConstraint *) _constraintWithRelation: (NSLayoutRelation) relation constant: (CGFloat) c {
    return [NSLayoutConstraint constraintWithItem: [_to item]
                                        attribute: [_to attribute]
                                        relatedBy: relation
                                           toItem: [_from item]
                                        attribute: [_from attribute]
                                       multiplier: 1
                                         constant: c];
}

- (NSLayoutAnchor *) _distanceStart {
    return _from;
}

- (NSLayoutAnchor *) _distanceEnd {
    return _to;
}

- (NSString *) name {
    return [NSString stringWithFormat: @"%@ - %@", [_to name], [_from name]];
}

@end

@implementation NSLayoutXAxisAnchor

- (NSLayoutDimension *) anchorWithOffsetToAnchor: (NSLayoutXAxisAnchor *) otherAnchor {
    return [[[_NSLayoutOffsetDimension alloc] initFromAnchor: self toAnchor: otherAnchor] autorelease];
}

- (NSLayoutConstraint *) constraintEqualToSystemSpacingAfterAnchor: (NSLayoutXAxisAnchor *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationEqual anchor: anchor multiplier: 1 constant: systemSpacing * m];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToSystemSpacingAfterAnchor: (NSLayoutXAxisAnchor *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual anchor: anchor multiplier: 1 constant: systemSpacing * m];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToSystemSpacingAfterAnchor: (NSLayoutXAxisAnchor *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual anchor: anchor multiplier: 1 constant: systemSpacing * m];
}

@end

@implementation NSLayoutYAxisAnchor

- (NSLayoutDimension *) anchorWithOffsetToAnchor: (NSLayoutYAxisAnchor *) otherAnchor {
    return [[[_NSLayoutOffsetDimension alloc] initFromAnchor: self toAnchor: otherAnchor] autorelease];
}

- (NSLayoutConstraint *) constraintEqualToSystemSpacingBelowAnchor: (NSLayoutYAxisAnchor *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationEqual anchor: anchor multiplier: 1 constant: systemSpacing * m];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToSystemSpacingBelowAnchor: (NSLayoutYAxisAnchor *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual anchor: anchor multiplier: 1 constant: systemSpacing * m];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToSystemSpacingBelowAnchor: (NSLayoutYAxisAnchor *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual anchor: anchor multiplier: 1 constant: systemSpacing * m];
}

@end

@implementation NSLayoutDimension

- (NSLayoutConstraint *) _constraintWithRelation: (NSLayoutRelation) relation constant: (CGFloat) c {
    return [NSLayoutConstraint constraintWithItem: _item
                                        attribute: _attribute
                                        relatedBy: relation
                                           toItem: nil
                                        attribute: NSLayoutAttributeNotAnAttribute
                                       multiplier: 1
                                         constant: c];
}

- (NSLayoutConstraint *) constraintEqualToConstant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationEqual constant: c];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToConstant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual constant: c];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToConstant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual constant: c];
}

- (NSLayoutConstraint *) constraintEqualToAnchor: (NSLayoutDimension *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationEqual anchor: anchor multiplier: m constant: 0];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToAnchor: (NSLayoutDimension *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual anchor: anchor multiplier: m constant: 0];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToAnchor: (NSLayoutDimension *) anchor multiplier: (CGFloat) m {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual anchor: anchor multiplier: m constant: 0];
}

- (NSLayoutConstraint *) constraintEqualToAnchor: (NSLayoutDimension *) anchor multiplier: (CGFloat) m constant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationEqual anchor: anchor multiplier: m constant: c];
}

- (NSLayoutConstraint *) constraintGreaterThanOrEqualToAnchor: (NSLayoutDimension *) anchor multiplier: (CGFloat) m constant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationGreaterThanOrEqual anchor: anchor multiplier: m constant: c];
}

- (NSLayoutConstraint *) constraintLessThanOrEqualToAnchor: (NSLayoutDimension *) anchor multiplier: (CGFloat) m constant: (CGFloat) c {
    return [self _constraintWithRelation: NSLayoutRelationLessThanOrEqual anchor: anchor multiplier: m constant: c];
}

@end
