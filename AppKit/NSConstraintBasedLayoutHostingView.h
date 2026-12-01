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

typedef struct _NSBaselineOffset {
    CGFloat firstTextBaseline;
    CGFloat lastTextBaseline;
} _NSBaselineOffset;

// The class SwiftUI's PlatformViewHost derives from: a view that hosts one view, sizes itself to it and tells its
// container when the hosted view's layout metrics change. The class and its method names are those macOS has (its
// methods were listed through the Objective-C runtime, and its behaviour observed, on macOS 26.7.3); the rest is
// Darling's own: the host starts as large as the hosted view, at the origin; the hosted view fills it and follows its
// size; -sizeThatFits: is the size the hosted view asks for (intrinsic, else by constraints, else its frame) whatever
// the size offered; the baseline offsets are the hosted view's (macOS answers a "none" value for a view without a baseline of its own, which this does not reproduce); the host has no intrinsic size of its own.
@interface _NSConstraintBasedLayoutHostingView : NSView {
    NSView *_hostedView;
}

// The view hosted: a subview of the receiver that fills its bounds. Setting it removes the previous one.
@property(retain, nullable) NSView *hostedView;

- (instancetype) initWithHostedView: (NSView *) view;
- (NSSize) sizeThatFits: (NSSize) size;
- (void) sizeToFit;
- (NSSize) _layoutSizeThatFits: (NSSize) size fixedAxes: (unsigned long long) axes;
- (BOOL) _layoutHeightDependsOnWidth;
- (_NSBaselineOffset) _baselineOffsetsAtSize: (NSSize) size;
- (void) _layoutMetricsInvalidatedForHostedView;
- (void) _intrinsicContentSizeInvalidatedForChildView: (id) view;
- (void) _setFrameWithAlignmentRect: (NSRect) rect;

@end
