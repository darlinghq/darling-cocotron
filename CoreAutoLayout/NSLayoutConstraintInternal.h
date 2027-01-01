/*
 This file is part of Darling.

 Copyright (C) 2026 Lubos Dolezel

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

// Used by NSView to link a constraint with the view that stores it. Not
// installed.
@interface NSLayoutConstraint (NSLayoutConstraintInternal)
// A constraint whose public first item and attribute (what -firstItem and -firstAttribute answer, which may be
// nil and NSLayoutAttributeNotAnAttribute) differ from the item and attribute the layout engine solves, such as a
// private layout guide of the view that makes it. A nil solver item makes the public ones the solved ones.
- (instancetype) _initWithItem: (id) item
                     attribute: (NSLayoutAttribute) attribute
                     relatedBy: (NSLayoutRelation) relation
                        toItem: (id) secondItem
                     attribute: (NSLayoutAttribute) secondAttribute
                    multiplier: (CGFloat) multiplier
                      constant: (CGFloat) constant
                    solverItem: (id) solverItem
               solverAttribute: (NSLayoutAttribute) solverAttribute;
// A constraint between two anchors of which one or both are distances.
// QUIRK: the constraint answers nil and NSLayoutAttributeNotAnAttribute as the item and attribute of a distance, and the
// distance as its anchor. Not documented. Evidence: black-box observation on macOS 26.7.3 (tier 2).
// Test: tests/appkit-layout-anchor-distances.m
- (instancetype) _initWithAnchor: (NSLayoutAnchor *) anchor
                       relatedBy: (NSLayoutRelation) relation
                        toAnchor: (NSLayoutAnchor *) secondAnchor
                      multiplier: (CGFloat) multiplier
                        constant: (CGFloat) constant;
// The distance on that side of the constraint, nil for one with an item (or a constant).
- (NSLayoutAnchor *) _firstDistance;
- (NSLayoutAnchor *) _secondDistance;
// The public items, with both items of a distance in place of its missing one: returns how many, 2 to 4. They may be nil.
- (NSUInteger) _getItems: (id *) items;
// The first item and attribute the layout engine solves and activation finds the owner from.
- (id) _solverItem;
- (NSLayoutAttribute) _solverAttribute;
// Records the view as the constraint's owner and marks it active. A
// constraint owned by another view is first removed from that view.
- (void) _attachToOwner: (id) owner;
// Clears the owner link and marks the constraint inactive when the owner is
// the given view. A view detaches the constraints it attached without listing
// them in -constraints this way: -removeConstraint: ignores those. -setActive:NO
// on such a constraint detaches it too, and -setActive:YES attaches it to that
// view again, still unlisted.
- (void) _detachFromOwner: (id) owner;
// How much the constraint's error counts against the others of its priority when the layout
// engine cannot meet them all, positive; 1 by default. A small weight (1e-3) breaks ties between
// equally good layouts without moving one of weight 1. Not archived.
- (double) _tierWeight;
- (void) _setTierWeight: (double) weight;
// Another number after each change of the constant, the priority, the weight and whether the constraint is active, and never
// one that another constraint had. The items, attributes, relation and multiplier of a constraint do not change.
- (uint64_t) _layoutRevision;
@end

@interface NSLayoutAnchor (NSLayoutAnchorInternal)
// The two anchors a distance (-anchorWithOffsetToAnchor:) is between; nil for an anchor of one item.
- (NSLayoutAnchor *) _distanceStart;
- (NSLayoutAnchor *) _distanceEnd;
@end

// Implemented by owners (NSView) that want to hear when an installed constraint's constant or
// priority changes.
@interface NSObject (NSLayoutConstraintOwner)
- (void) _layoutConstraintDidChange: (NSLayoutConstraint *) constraint;
// The constraints the owner lists; one it owns but does not list is held privately (NSView -_layoutEngineConstraints).
- (NSArray *) constraints;
@end
// The largest constant a constraint takes, and the largest size the root of a layout has in it.
#define DarlingLayoutConstantLimit 1e10

