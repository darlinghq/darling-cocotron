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

// GUESS: the height is the fitting height of a view laid out by constraints, else the height of its frame, read when it
// is attached; a later change of it is not followed.
- (void) _attachToItem: (NSSplitViewItem *) item {
    NSView *view = [self view];

    _splitViewItem = item;
    _viewTranslatedMask = [view translatesAutoresizingMaskIntoConstraints];
    _accessoryHeight = _viewTranslatedMask ? 0 : [view fittingSize].height;
    if (_accessoryHeight <= 0)
        _accessoryHeight = NSHeight([view frame]);
    _containerView = [[NSSplitViewItemHostView alloc]
            initWithFrame: NSMakeRect(0, 0, NSWidth([view frame]), _accessoryHeight)];
    [(NSSplitViewItemHostView *) _containerView hostView: view];
}

- (void) _detach {
    NSView *view = [(NSSplitViewItemHostView *) _containerView hostedView];

    _splitViewItem = nil;
    [(NSSplitViewItemHostView *) _containerView hostView: nil];
    [view setTranslatesAutoresizingMaskIntoConstraints: _viewTranslatedMask];
    [_containerView removeFromSuperview];
    [_containerView release];
    _containerView = nil;
}

// The documentation of the remove methods of NSSplitViewItem names this as the other way to remove an accessory.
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
