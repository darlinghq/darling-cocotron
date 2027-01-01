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

// What the layout engine asks of the views and layout guides it solves. NSView and
// NSLayoutGuide (AppKit) and UIView and UILayoutGuide (UIKitCore) implement these
// methods; CoreAutoLayout sits below both, so it imports neither. NSRect and NSEdgeInsets
// have the layouts of CGRect and UIEdgeInsets. Not installed.
#import <Foundation/Foundation.h>

@class NSLayoutConstraint;

/* The margin attributes, which UIKit's NSLayoutAttribute has and AppKit's does not. */
enum {
    DarlingLayoutAttributeLeftMargin = 13,
    DarlingLayoutAttributeRightMargin,
    DarlingLayoutAttributeTopMargin,
    DarlingLayoutAttributeBottomMargin,
    DarlingLayoutAttributeLeadingMargin,
    DarlingLayoutAttributeTrailingMargin,
    DarlingLayoutAttributeCenterXWithinMargins,
    DarlingLayoutAttributeCenterYWithinMargins,
};

@protocol DarlingLayoutView <NSObject>
// Public in both AppKit and UIKit, with the same meaning.
- (NSArray *) constraints;
- (NSArray *) subviews;
- (NSArray *) layoutGuides;
- (id) superview;
- (NSRect) bounds;
- (NSRect) frame;
- (void) setFrame: (NSRect) frame;
- (BOOL) translatesAutoresizingMaskIntoConstraints;
- (NSUInteger) autoresizingMask;
- (NSEdgeInsets) alignmentRectInsets;
@optional
// Whether the view has a pass of its own for its contents. Taken as NO without it.
- (BOOL) _layoutIsAlone;
/* The insets from the view's edges that the margin attributes refer to. UIView
 * answers its layoutMargins; a view without the method has none. */
- (NSEdgeInsets) _layoutMargins;
/* The item an attribute of this view stands for in a constraint with another item, if not the view itself: the
 * edges of a UIScrollView are those of its content for the views it scrolls. It must be a guide the view lists. */
- (id) _layoutItemForAttribute: (NSInteger) attribute inConstraintWithItem: (id) other;
/* The intrinsic size with text wrapped at a frame width, unwrapped for 0. Only views that wrap text have it. */
- (NSSize) _intrinsicContentSizeForLayoutWidth: (CGFloat) width;
/* Whether that size depends on the width now. A view with the method above has this one. */
- (BOOL) _wrapsAtLayoutWidth;
/* YES for a view whose intrinsic size may be another one without an invalidation: each pass asks for it again. */
- (BOOL) _layoutSizeChangesSilently;
/* The frame without the view's transform, which layout does not see, and how a pass sets it. A view without them has
 * its frame. */
- (NSRect) _layoutPlacedFrame;
- (void) _layoutPlaceAt: (NSRect) frame;
/* Public in AppKit and UIKit. */
- (id) window;
@required
- (NSRect) convertRect: (NSRect) rect toView: (id) view;

// Where AppKit and UIKit differ.
- (BOOL) _layoutIsFlipped;
- (BOOL) _layoutIsRightToLeft;
- (BOOL) _layoutIsDescendantOf: (id) view;
// axis: 0 horizontal, 1 vertical.
- (float) _layoutHuggingPriorityForAxis: (NSInteger) axis;
- (float) _layoutCompressionPriorityForAxis: (NSInteger) axis;
- (CGFloat) _layoutFirstBaselineOffsetFromTop;
- (CGFloat) _layoutLastBaselineOffsetFromBottom;
// Whether the frames of subviews leave out the bounds origin (a scrolling container, where
// the origin is the scroll position and no layout input).
- (BOOL) _layoutIgnoresBoundsOrigin;

// The intrinsic size the solver uses; -1 in a dimension without one.
- (NSSize) _intrinsicContentSizeForLayout;
// The layout generation at which the intrinsic size was last invalidated, 0 if never.
- (uint64_t) _intrinsicInvalidatedAt;
// The stamp (DarlingLayoutNextStamp) of the view's latest change of anything the engine keeps of it, and of the latest one of it
// or a view below it: its intrinsic size, size and content priorities; its subviews, constraints and guides, also those it
// keeps to itself; whether it translates its autoresizing mask, is flipped, lays out right to left, is alone or ignores its
// bounds origin. A view added to another has changed. The constraints themselves are not meant: they have revisions.
- (uint64_t) _layoutChangedAt;
- (uint64_t) _layoutSubtreeChangedAt;
// Guides and constraints a view keeps to itself, solved with the public ones.
- (NSArray *) _layoutEngineGuides;
- (NSArray *) _layoutEngineConstraints;
// Sent to the superview after a pass gave one of its views a new frame.
- (void) _solverMovedSubview;
@end

@protocol DarlingLayoutGuideItem <NSObject>
- (id) owningView;
// The solved rectangle, in the owning view's coordinates.
- (void) _layoutSetFrame: (NSRect) frame;
@optional
// NO lets the solver give the guide a negative size; without the method its size is at least zero.
- (BOOL) _layoutHasSizeFloor;
@end
