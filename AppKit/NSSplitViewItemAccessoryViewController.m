/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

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

#import "NSSplitViewItemInternal.h"

// NSSplitViewItem shows the view above or below the view of the item. automaticallyAppliesContentInsets is stored only.
@implementation NSSplitViewItemAccessoryViewController

// A hidden accessory takes no height and stays in its place in the view hierarchy (documented).
- (BOOL) isHidden {
    return _hidden;
}

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    [_splitViewItem _tileAccessories];
}
@synthesize automaticallyAppliesContentInsets = _automaticallyAppliesContentInsets;

- (instancetype) initWithNibName: (NSString *) nibName bundle: (NSBundle *) bundle {
    if ((self = [super initWithNibName: nibName bundle: bundle]) != nil)
        _automaticallyAppliesContentInsets = YES;
    return self;
}

- (NSSplitViewItem *) _splitViewItem {
    return _splitViewItem;
}

- (NSView *) _containerView {
    return _containerView;
}

- (CGFloat) _accessoryHeight {
    return _accessoryHeight;
}

- (void) _attachToItem: (NSSplitViewItem *) item {
    NSView *view = [self view];

    _splitViewItem = item;
    _viewTranslatedMask = [view translatesAutoresizingMaskIntoConstraints];
    _viewSize = [view frame].size;
    _accessoryHeight = 0;
    _containerView = [[NSSplitViewItemHostView alloc] initWithFrame: NSMakeRect(0, 0, _viewSize.width, _viewSize.height)];
    [(NSSplitViewItemHostView *) _containerView hostView: view];
    [(NSSplitViewItemHostView *) _containerView setAccessory: self];
    [self _measure];
}

// GUESS: a view with constraints (or laid out by them, or without a frame) is as high as its fitting size; any other, and
// one whose fitting size is 0, as high as the frame it came with.
- (BOOL) _measure {
    NSView *view = [(NSSplitViewItemHostView *) _containerView hostedView];
    CGFloat height = _viewSize.height;

    if (view != nil && (!_viewTranslatedMask || [[view constraints] count] > 0 || height <= 0)) {
        CGFloat fitting = [view fittingSize].height;

        if (fitting > 0)
            height = fitting;
    }
    if (height == _accessoryHeight)
        return NO;
    _accessoryHeight = height;
    return YES;
}

- (void) _detach {
    NSView *view = [(NSSplitViewItemHostView *) _containerView hostedView];

    _splitViewItem = nil;
    [(NSSplitViewItemHostView *) _containerView setAccessory: nil];
    [(NSSplitViewItemHostView *) _containerView hostView: nil];
    [view setTranslatesAutoresizingMaskIntoConstraints: _viewTranslatedMask];
    [view setFrameSize: _viewSize];
    [_containerView removeFromSuperview];
    [_containerView release];
    _containerView = nil;
}

// The documentation of the remove methods of NSSplitViewItem names this as the other way to remove an accessory.
// GUESS: that is all it does here. The note suggests that on macOS the accessory is a child of another view controller;
// whether and of which one it is made a child here is not decided. The split view controller would turn it into a split
// view item; the item's own view controller could be the parent.
- (void) removeFromParentViewController {
    [[self retain] autorelease];
    [_splitViewItem _removeAccessory: self];
    [super removeFromParentViewController];
}

- (void) dealloc {
    [_containerView release];
    [super dealloc];
}

// An accessory loaded from a nib takes this path, not the one above.
- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil)
        _automaticallyAppliesContentInsets = YES;
    return self;
}

@end
