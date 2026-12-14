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

// title and attributedTitle describe the same text: setting either updates the other. The header requires nonnull
// values, so a nil title is taken as the empty string (macOS raises NSInternalInconsistencyException for it).
// QUIRK: a new item answers the title "Field" until one is set. Not documented. Evidence: black-box observation on
// macOS 26.7.3 and Mojave 10.14.4 (tier 2). Test: tests/appkit-path-control-item.m (test_quirk_default_title_is_field)
@implementation NSPathControlItem

- (instancetype) init {
    if ((self = [super init]) != nil) {
        _title = @"Field";
        _attributedTitle = [[NSAttributedString alloc] initWithString: @"Field"];
    }
    return self;
}

- (instancetype) _initWithURL: (NSURL *) url {
    if ((self = [self init]) != nil)
        _URL = [url copy];
    return self;
}

- (void) dealloc {
    [_title release];
    [_attributedTitle release];
    [_image release];
    [_URL release];
    [super dealloc];
}

- (NSString *) title {
    @synchronized (self) {
        return [[_title retain] autorelease];
    }
}

- (void) setTitle: (NSString *) title {
    NSString *copy = [(title != nil ? title : @"") copy];
    NSAttributedString *attributed = [[NSAttributedString alloc] initWithString: copy];
    @synchronized (self) {
        [_title release];
        _title = copy;
        [_attributedTitle release];
        _attributedTitle = attributed;
    }
}

- (NSAttributedString *) attributedTitle {
    @synchronized (self) {
        return [[_attributedTitle retain] autorelease];
    }
}

- (void) setAttributedTitle: (NSAttributedString *) attributedTitle {
    NSAttributedString *copy = [(attributedTitle != nil ? attributedTitle : [[[NSAttributedString alloc] initWithString: @""] autorelease]) copy];
    NSString *string = [[copy string] copy];
    @synchronized (self) {
        [_attributedTitle release];
        _attributedTitle = copy;
        [_title release];
        _title = string;
    }
}

- (NSImage *) image {
    @synchronized (self) {
        return [[_image retain] autorelease];
    }
}

- (void) setImage: (NSImage *) image {
    @synchronized (self) {
        if (image == _image)
            return;
        [_image release];
        _image = [image retain];
    }
}

- (NSURL *) URL {
    return _URL;
}

@end
