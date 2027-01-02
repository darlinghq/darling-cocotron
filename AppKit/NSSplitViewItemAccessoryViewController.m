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

#import <AppKit/NSStoryboard-Private.h>
#import "NSSplitViewItemInternal.h"
#import <AppKit/NSScrollEdgeEffectStyle.h>
#import <objc/runtime.h>

// NSSplitViewItem shows the view above or below the view of the item. automaticallyAppliesContentInsets is stored only.
static const char preferredEdgeStyleKey;

@implementation NSSplitViewItemAccessoryViewController

// A hidden accessory takes no height and stays in its place in the view hierarchy (documented).
- (BOOL) isHidden {
    return _hidden;
}

- (void) setHidden: (BOOL) hidden {
    _hidden = hidden;
    [_splitViewItem _tileAccessories];
}

// Stored only: no scroll edge effect is drawn here.
- (NSScrollEdgeEffectStyle *) preferredScrollEdgeEffectStyle {
    return objc_getAssociatedObject(self, &preferredEdgeStyleKey);
}

- (void) setPreferredScrollEdgeEffectStyle: (NSScrollEdgeEffectStyle *) style {
    objc_setAssociatedObject(self, &preferredEdgeStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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

- (void) _setAccessoryParent: (NSViewController *) parent {
    if ([self parentViewController] == parent)
        return;
    [[self retain] autorelease];
    [[self parentViewController] _dropAccessory: self];
    [parent _adoptAccessory: self];
}

// Recorded on macOS 26.7.3 (https://github.com/cristim/darling/actions/runs/51998759136): the parent view controller of
// an accessory is the item's view controller.
- (void) _attachToItem: (NSSplitViewItem *) item {
    NSView *view = [self view];

    [self _setAccessoryParent: [item viewController]];
    _splitViewItem = item;
    _viewTranslatedMask = [view translatesAutoresizingMaskIntoConstraints];
    _viewSize = [view frame].size;
    _accessoryHeight = 0;
    _containerView = [[NSSplitViewItemHostView alloc] initWithFrame: NSMakeRect(0, 0, _viewSize.width, _viewSize.height)];
    [(NSSplitViewItemHostView *) _containerView hostView: view];
    [(NSSplitViewItemHostView *) _containerView setAccessory: self];
    [self _measure];
}

// Recorded on macOS 26.7.3 (https://github.com/cristim/darling/actions/runs/51998759136): the height comes from
// constraints only. A view that has just a frame gets 0, and later content and changed constants are followed.
- (BOOL) _measure {
    NSView *view = [(NSSplitViewItemHostView *) _containerView hostedView];
    CGFloat height = [view fittingSize].height;

    if (height == _accessoryHeight)
        return NO;
    _accessoryHeight = height;
    return YES;
}

- (void) _detach {
    NSView *view = [(NSSplitViewItemHostView *) _containerView hostedView];

    _splitViewItem = nil;
    [self _setAccessoryParent: nil];
    [(NSSplitViewItemHostView *) _containerView setAccessory: nil];
    [(NSSplitViewItemHostView *) _containerView hostView: nil];
    [view setTranslatesAutoresizingMaskIntoConstraints: _viewTranslatedMask];
    // Darling's own: on macOS 26.7.3 the view did not have its old height right after the removal (run 51998759136).
    [view setFrameSize: _viewSize];
    [_containerView removeFromSuperview];
    [_containerView release];
    _containerView = nil;
}

// The documentation of the remove methods of NSSplitViewItem names this as the other way to remove an accessory.
- (void) removeFromParentViewController {
    [[self retain] autorelease];
    if (_splitViewItem != nil)
        [_splitViewItem _removeAccessory: self];
    else
        [super removeFromParentViewController];
}

- (void) dealloc {
    [_containerView release];
    [super dealloc];
}

// An accessory loaded from a nib takes this path, not the one above.
- (instancetype) initWithCoder: (NSCoder *) coder {
#if __BLOCKS__
    id made = _NSStoryboardControllerFromCreator(self, [NSSplitViewItemAccessoryViewController class], coder);
    if (made != nil)
        return made;
#endif
    if ((self = [super initWithCoder: coder]) != nil)
        _automaticallyAppliesContentInsets = YES;
    return self;
}

@end
