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

#import <AppKit/NSWindowTab.h>
#import <AppKit/NSWindow.h>
#import <AppKit/NSWindowTabGroup+Private.h>
#import <Foundation/NSAttributedString.h>
#import <Foundation/NSLegacyIvarAccess.h>

@implementation NSWindowTab

- (instancetype) _initWithWindow: (NSWindow *) window {
    if ((self = [super init]) != nil)
        NS_EXTRA(NSWindowTab, self)->_window = window;
    return self;
}

- (void) _windowWillDeallocate {
    NS_EXTRA(NSWindowTab, self)->_window = nil;
}

- (void) dealloc {
    [NS_EXTRA(NSWindowTab, self)->_title release];
    [NS_EXTRA(NSWindowTab, self)->_toolTip release];
    [NS_EXTRA(NSWindowTab, self)->_attributedTitle release];
    [NS_EXTRA(NSWindowTab, self)->_accessoryView release];
    NS_EXTRA_FREE(NSWindowTab, self);
    [super dealloc];
}

- (NSString *) title {
    NSString *title = NS_EXTRA(NSWindowTab, self)->_title ?: [NS_EXTRA(NSWindowTab, self)->_window title];

    // Not measured: the value once the window is gone.
    return title ?: @"";
}

- (void) setTitle: (NSString *) title {
    title = [title copy];
    [NS_EXTRA(NSWindowTab, self)->_title release];
    NS_EXTRA(NSWindowTab, self)->_title = title;
    [[NS_EXTRA(NSWindowTab, self)->_window _tabGroupIfMade] _redrawTabBars];
}

- (NSString *) toolTip {
    return NS_EXTRA(NSWindowTab, self)->_toolTip ?: [self title];
}

- (void) setToolTip: (NSString *) toolTip {
    toolTip = [toolTip copy];
    [NS_EXTRA(NSWindowTab, self)->_toolTip release];
    NS_EXTRA(NSWindowTab, self)->_toolTip = toolTip;
    [[NS_EXTRA(NSWindowTab, self)->_window _tabGroupIfMade] _redrawTabBars];
}

- (NSAttributedString *) attributedTitle {
    return NS_EXTRA(NSWindowTab, self)->_attributedTitle;
}

- (void) setAttributedTitle: (NSAttributedString *) title {
    title = [title copy];
    [NS_EXTRA(NSWindowTab, self)->_attributedTitle release];
    NS_EXTRA(NSWindowTab, self)->_attributedTitle = title;
    [[NS_EXTRA(NSWindowTab, self)->_window _tabGroupIfMade] _redrawTabBars];
}

- (NSView *) accessoryView {
    return NS_EXTRA(NSWindowTab, self)->_accessoryView;
}

// macOS also puts the view into its tab bar, which Darling's does not do yet.
- (void) setAccessoryView: (NSView *) view {
    [view setTranslatesAutoresizingMaskIntoConstraints: NO];
    [view retain];
    [NS_EXTRA(NSWindowTab, self)->_accessoryView release];
    NS_EXTRA(NSWindowTab, self)->_accessoryView = view;
}

@end
