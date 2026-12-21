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

#import <AppKit/NSBackgroundExtensionView.h>

// The extension effect (filling the container around the content past the safe area) is not
// rendered; only the content view hosting and its automatic placement are implemented. The content is
// re-placed when the frame, the additional safe area insets or the superview change. A nib-loaded
// instance does not recover its contentView from the archive (the archive key is not public).
@implementation NSBackgroundExtensionView

- (instancetype) initWithFrame: (NSRect) frame {
    if ((self = [super initWithFrame: frame]) != nil)
        _automaticallyPlacesContentView = YES;
    return self;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil)
        _automaticallyPlacesContentView = YES;
    return self;
}

- (void) dealloc {
    [_contentView release];
    [super dealloc];
}

- (NSView *) contentView {
    @synchronized (self) {
        return [[_contentView retain] autorelease];
    }
}

- (void) setContentView: (NSView *) contentView {
    if (contentView == _contentView)
        return;
    @synchronized (self) {
        [_contentView removeFromSuperview];
        [_contentView release];
        _contentView = [contentView retain];
    }
    if (_contentView != nil) {
        [self addSubview: _contentView];
        [self _placeContentView];
    }
}

- (BOOL) automaticallyPlacesContentView {
    return _automaticallyPlacesContentView;
}

- (void) setAutomaticallyPlacesContentView: (BOOL) automatically {
    _automaticallyPlacesContentView = automatically;
    [self _placeContentView];
}

- (void) _placeContentView {
    if (_automaticallyPlacesContentView && _contentView != nil && [_contentView superview] == self)
        [_contentView setFrame: [self safeAreaRect]];
}

- (void) setAdditionalSafeAreaInsets: (NSEdgeInsets) insets {
    [super setAdditionalSafeAreaInsets: insets];
    [self _placeContentView];
}

- (void) viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    [self _placeContentView];
}

- (void) setFrameSize: (NSSize) size {
    [super setFrameSize: size];
    [self _placeContentView];
}

@end
