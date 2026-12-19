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

#import <AppKit/NSScrubberLayout.h>

// Defaults observed on macOS 26.1: -init gives alpha 1, a zero frame and itemIndex -1;
// +layoutAttributesForItemAtIndex: gives the same with itemIndex set. The header says subclasses
// must implement isEqual:, hash and NSCopying, so the base class does too; there is no documented or
// probed copy/equality behaviour, so copies carry the three properties and equality compares the
// class and the three properties.
@implementation NSScrubberLayoutAttributes

@synthesize itemIndex = _itemIndex;
@synthesize frame = _frame;
@synthesize alpha = _alpha;

+ (instancetype) layoutAttributesForItemAtIndex: (NSInteger) index {
    NSScrubberLayoutAttributes *attributes = [[[self alloc] init] autorelease];
    attributes->_itemIndex = index;
    return attributes;
}

- (instancetype) init {
    if ((self = [super init]) != nil) {
        _itemIndex = -1;
        _alpha = 1;
    }
    return self;
}

- (id) copyWithZone: (NSZone *) zone {
    NSScrubberLayoutAttributes *copy = [[[self class] allocWithZone: zone] init];
    copy->_itemIndex = _itemIndex;
    copy->_frame = _frame;
    copy->_alpha = _alpha;
    return copy;
}

- (BOOL) isEqual: (id) other {
    if (other == self)
        return YES;
    if ([other class] != [self class])
        return NO;
    NSScrubberLayoutAttributes *o = other;
    return _itemIndex == o->_itemIndex && NSEqualRects(_frame, o->_frame) && _alpha == o->_alpha;
}

- (NSUInteger) hash {
    return (NSUInteger) _itemIndex;
}

@end
