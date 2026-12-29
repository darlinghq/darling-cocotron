/*
 This file is part of Darling.

 Copyright (C) 2019 Lubos Dolezel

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

#import <AppKit/NSCustomTouchBarItem.h>
#import "NSStubForwarding-Private.h"

@implementation NSCustomTouchBarItem

@synthesize view = _view;
@synthesize customizationLabel = _customizationLabel;

NS_STUB_FORWARDING

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super initWithCoder: coder]) != nil) {
        if ([coder allowsKeyedCoding]) {
            // GUESS: keyed archive keys mirror the property names.
            if ([coder containsValueForKey: @"NSCustomTouchBarItemView"])
                _view = [[coder decodeObjectForKey: @"NSCustomTouchBarItemView"] retain];
            if ([coder containsValueForKey: @"NSCustomTouchBarItemCustomizationLabel"])
                _customizationLabel = [[coder decodeObjectForKey: @"NSCustomTouchBarItemCustomizationLabel"] copy];
        }
    }
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    [super encodeWithCoder: coder];
    if ([coder allowsKeyedCoding]) {
        if (_view != nil)
            [coder encodeObject: _view forKey: @"NSCustomTouchBarItemView"];
        if (_customizationLabel != nil)
            [coder encodeObject: _customizationLabel forKey: @"NSCustomTouchBarItemCustomizationLabel"];
    }
}

- (void) dealloc {
    [_view release];
    [_customizationLabel release];
    [super dealloc];
}

@end

@implementation NSButtonGroupTouchBarItem

NS_STUB_FORWARDING

@end
