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

#import <AppKit/NSPathControlItem.h>
#import <AppKit/NSPathControlItem-Private.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPathComponentCell.h>
#import <Foundation/NSLegacyIvarAccess.h>

// title and attributedTitle describe the same text: setting either updates the other. The header requires nonnull
// values, so a nil title is taken as the empty string (macOS raises NSInternalInconsistencyException for it).
// QUIRK: a new item answers the title "Field" until one is set. Not documented. Evidence: black-box observation on
// macOS 26.7.3 and Mojave 10.14.4 (tier 2). Test: tests/appkit-path-control-item.m (test_quirk_default_title_is_field)
@implementation NSPathControlItem

- (instancetype) init {
    if ((self = [super init]) != nil) {
        NS_EXTRA(NSPathControlItem, self)->_title = @"Field";
        NS_EXTRA(NSPathControlItem, self)->_attributedTitle = [[NSAttributedString alloc] initWithString: @"Field"];
    }
    return self;
}

- (instancetype) _initWithURL: (NSURL *) url {
    if ((self = [self init]) != nil)
        NS_EXTRA(NSPathControlItem, self)->_URL = [url copy];
    return self;
}

// The item and the cell that draws it stay the same: a later change of the item shows in the path.
- (void) _setComponentCell: (NSPathComponentCell *) cell {
    [cell retain];
    [NS_EXTRA(NSPathControlItem, self)->_componentCell release];
    NS_EXTRA(NSPathControlItem, self)->_componentCell = cell;
}

- (void) _updateComponentCell {
    NSPathComponentCell *cell = NS_EXTRA(NSPathControlItem, self)->_componentCell;
    if (cell == nil)
        return;
    [cell setAttributedStringValue: [self attributedTitle]];
    [cell setImage: [self image]];
    [[cell controlView] setNeedsDisplay: YES];
}

- (void) dealloc {
    [NS_EXTRA(NSPathControlItem, self)->_componentCell release];
    [NS_EXTRA(NSPathControlItem, self)->_title release];
    [NS_EXTRA(NSPathControlItem, self)->_attributedTitle release];
    [NS_EXTRA(NSPathControlItem, self)->_image release];
    [NS_EXTRA(NSPathControlItem, self)->_URL release];
    NS_EXTRA_FREE(NSPathControlItem, self);
    [super dealloc];
}

- (NSString *) title {
    @synchronized (self) {
        return [[NS_EXTRA(NSPathControlItem, self)->_title retain] autorelease];
    }
}

- (void) setTitle: (NSString *) title {
    NSString *copy = [(title != nil ? title : @"") copy];
    NSAttributedString *attributed = [[NSAttributedString alloc] initWithString: copy];
    @synchronized (self) {
        [NS_EXTRA(NSPathControlItem, self)->_title release];
        NS_EXTRA(NSPathControlItem, self)->_title = copy;
        [NS_EXTRA(NSPathControlItem, self)->_attributedTitle release];
        NS_EXTRA(NSPathControlItem, self)->_attributedTitle = attributed;
    }
    [self _updateComponentCell];
}

- (NSAttributedString *) attributedTitle {
    @synchronized (self) {
        return [[NS_EXTRA(NSPathControlItem, self)->_attributedTitle retain] autorelease];
    }
}

- (void) setAttributedTitle: (NSAttributedString *) attributedTitle {
    NSAttributedString *copy = [(attributedTitle != nil ? attributedTitle : [[[NSAttributedString alloc] initWithString: @""] autorelease]) copy];
    NSString *string = [[copy string] copy];
    @synchronized (self) {
        [NS_EXTRA(NSPathControlItem, self)->_attributedTitle release];
        NS_EXTRA(NSPathControlItem, self)->_attributedTitle = copy;
        [NS_EXTRA(NSPathControlItem, self)->_title release];
        NS_EXTRA(NSPathControlItem, self)->_title = string;
    }
    [self _updateComponentCell];
}

- (NSImage *) image {
    @synchronized (self) {
        return [[NS_EXTRA(NSPathControlItem, self)->_image retain] autorelease];
    }
}

- (void) setImage: (NSImage *) image {
    @synchronized (self) {
        if (image == NS_EXTRA(NSPathControlItem, self)->_image)
            return;
        [NS_EXTRA(NSPathControlItem, self)->_image release];
        NS_EXTRA(NSPathControlItem, self)->_image = [image retain];
    }
    [self _updateComponentCell];
}

- (NSURL *) URL {
    return NS_EXTRA(NSPathControlItem, self)->_URL;
}

@end
