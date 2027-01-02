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

#import <AppKit/NSTrackingSeparatorToolbarItem.h>

// Stores the split view and divider it names; the toolbar view aligns the item with that divider. The split view is
// retained, as documented.
@implementation NSTrackingSeparatorToolbarItem
@synthesize splitView = _splitView;
@synthesize dividerIndex = _dividerIndex;

+ (instancetype) trackingSeparatorToolbarItemWithIdentifier: (NSToolbarItemIdentifier) identifier
                                                  splitView: (NSSplitView *) splitView
                                               dividerIndex: (NSInteger) dividerIndex {
    NSTrackingSeparatorToolbarItem *item =
            [[self alloc] initWithItemIdentifier: identifier];
    item->_splitView = [splitView retain];
    item->_dividerIndex = dividerIndex;
    return [item autorelease];
}

// A separator takes next to no room: only a divider widens it.
- (instancetype) initWithItemIdentifier: (NSToolbarItemIdentifier) identifier {
    self = [super initWithItemIdentifier: identifier];
    [self setMinSize: NSMakeSize(1, 1)];
    [self setMaxSize: NSMakeSize(1, 1)];
    return self;
}

// NSToolbarItem copies with NSCopyObject, which shares _splitView without
// retaining it.
- (id) copyWithZone: (NSZone *) zone {
    NSTrackingSeparatorToolbarItem *copy = [super copyWithZone: zone];
    copy->_splitView = [_splitView retain];
    return copy;
}

- (void) dealloc {
    [_splitView release];
    [super dealloc];
}

@end
