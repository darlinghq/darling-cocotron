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

// The class SwiftUI's PlatformViewHost derives from: a view that hosts one view, sizes itself to it and tells
// its container when the hosted view's layout metrics change. The class exists on macOS; its methods here are
// Darling's reading of what they are for (GUESS), not a copy of AppKit's.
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
