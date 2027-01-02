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

#import <AppKit/NSView.h>

// Not installed.
@interface NSView (NSViewLayoutInternal)
// Sent to a view's superview by -invalidateIntrinsicContentSize. A container
// that arranges its subviews from their intrinsic sizes without constraints
// overrides it to arrange them again; the default forwards to the superview so
// an ancestor container (such as a toolbar item view) hears about descendant changes.
- (void) _subviewIntrinsicContentSizeDidChange: (NSView *) subview;
// QUIRK: sent by -invalidateIntrinsicContentSize to the direct superview only, whatever its class. The default does
// nothing; SwiftUI's host of an NSView overrides it to measure the view again. Not documented. Evidence: black-box
// observation on macOS 26.7.3 (tier 2). Test: tests/appkit-view-invalidate-tells-superview.m
- (void) _intrinsicContentSizeInvalidatedForChildView: (NSView *) view;
// Sent to a view's superview when the view's content hugging priority changes, for a container
// that arranges its subviews itself; the default does nothing.
- (void) _subviewContentHuggingPriorityDidChange: (NSView *) subview;
// The intrinsic size the constraint solver uses for the view. By default the
// public -intrinsicContentSize; a text field that wraps at the width layout
// gives it answers the height of its wrapped text there.
- (NSSize) _intrinsicContentSizeForLayout;
- (NSSize) _activeContentSize: (NSSize) size;
- (void) _updateLayoutMarginsGuide;
// The layout generation at which the view's intrinsic size was last invalidated, 0 if never.
- (uint64_t) _intrinsicInvalidatedAt;
// The content hugging priority of a view whose priority was not set: NSLayoutPriorityDefaultLow,
// unless the class (or its state, as a button's bezel) calls for another one.
- (NSLayoutPriority) _defaultContentHuggingPriorityForOrientation: (NSLayoutConstraintOrientation) orientation;
// Sent to a view's superview after a layout pass gave the view a new frame; marks the superview as needing layout.
- (void) _solverMovedSubview;
// Layout guides and constraints a view keeps to itself, solved with its public ones but not listed by -layoutGuides
// or -constraints. Empty by default. Each guide's owningView is the view; each constraint is attached with
// -_attachToOwner: (active, owned by the view) and detached by the view with -_detachFromOwner:, never with
// -removeConstraint:, which ignores constraints -constraints does not list. The view detaches those naming a subview
// when the subview is removed: -removeFromSuperview deactivates only the constraints -constraints lists.
- (NSArray *) _layoutEngineGuides;
- (NSArray *) _layoutEngineConstraints;
// Sent by a view to itself after it changed either of those lists: the layout engine keeps what it read from them,
// without retaining it, and reads them again only when told.
- (void) _layoutEngineListsChanged;
// Whether a view of this thread is updating its constraints or being laid out.
+ (BOOL) _isLayingOut;
// Whether the guide is the one -safeAreaLayoutGuide made.
- (BOOL) _isSafeAreaGuide: (NSLayoutGuide *) guide;
@end
