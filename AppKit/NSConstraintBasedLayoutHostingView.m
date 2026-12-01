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

#import "NSConstraintBasedLayoutHostingView.h"

@implementation _NSConstraintBasedLayoutHostingView

+ (BOOL) requiresConstraintBasedLayout {
    return YES;
}

- (instancetype) initWithHostedView: (NSView *) view {
    self = [super initWithFrame: NSZeroRect];
    if (self != nil)
        [self setHostedView: view];
    return self;
}

- (void) dealloc {
    [_hostedView release];
    [super dealloc];
}

- (NSView *) hostedView {
    return _hostedView;
}

- (void) setHostedView: (NSView *) view {
    if (view == _hostedView)
        return;
    [_hostedView removeFromSuperview];
    [_hostedView release];
    _hostedView = [view retain];
    if (_hostedView != nil) {
        [_hostedView setFrame: [self bounds]];
        [_hostedView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        [self addSubview: _hostedView];
    }
    [self _layoutMetricsInvalidatedForHostedView];
}

- (void) willRemoveSubview: (NSView *) subview {
    if (subview == _hostedView) {
        [_hostedView release];
        _hostedView = nil;
    }
    [super willRemoveSubview: subview];
}

- (NSSize) sizeThatFits: (NSSize) size {
    return _hostedView != nil ? [_hostedView fittingSize] : NSZeroSize;
}

- (NSSize) _layoutSizeThatFits: (NSSize) size fixedAxes: (unsigned long long) axes {
    return [self sizeThatFits: size];
}

- (BOOL) _layoutHeightDependsOnWidth {
    return NO;
}

- (_NSBaselineOffset) _baselineOffsetsAtSize: (NSSize) size {
    _NSBaselineOffset offsets = { 0, 0 };
    return offsets;
}

- (void) sizeToFit {
    [self setFrameSize: [self sizeThatFits: NSZeroSize]];
}

- (NSSize) intrinsicContentSize {
    return [self sizeThatFits: NSZeroSize];
}

- (void) _layoutMetricsInvalidatedForHostedView {
    [self invalidateIntrinsicContentSize];
}

- (void) _intrinsicContentSizeInvalidatedForChildView: (id) view {
    [self invalidateIntrinsicContentSize];
}

- (void) _setFrameWithAlignmentRect: (NSRect) rect {
    [self setFrame: [self frameForAlignmentRect: rect]];
}

@end
