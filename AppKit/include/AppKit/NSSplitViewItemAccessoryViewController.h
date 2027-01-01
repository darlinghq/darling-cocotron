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

#import <AppKit/NSViewController.h>

@class NSScrollEdgeEffectStyle;

API_AVAILABLE(macos(26.0))
@interface NSSplitViewItemAccessoryViewController : NSViewController {
    NSView *_containerView; // holds the view while a split view item shows it
    id _splitViewItem;      // not retained: the item retains this controller
    CGFloat _accessoryHeight;
    NSSize _viewSize;       // of the view before it was attached
    BOOL _viewTranslatedMask;
    BOOL _hidden;
    BOOL _automaticallyAppliesContentInsets;
}

@property(getter=isHidden) BOOL hidden;
@property(nullable, retain) NSScrollEdgeEffectStyle *preferredScrollEdgeEffectStyle;
@property BOOL automaticallyAppliesContentInsets;

@end
