/*
 This file is part of Darling.

 Copyright (C) 2021 Lubos Dolezel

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

#import <AppKit/NSDynamicNamedColor+Private.h>

#import <AppKit/NSColorSpace.h>
#import <dispatch/dispatch.h>

@implementation NSDynamicNamedColor

- (instancetype) initWithName: (NSColorName) name {
    return [self initWithName: name function: NULL argument: nil];
}

// Observed (Xcode's _DVTDynamicColor) to override -resolvedColor; the base has no value to give.
- (NSColor *) resolvedColor {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSLog(@"%@ does not override -resolvedColor", [self class]);
    });
    return nil;
}

// NSColor_dynamic's primitives, archiving and alpha variant all resolve through this; a color that resolves
// to itself would recurse. A nil result is raised on by NSColor_dynamic.
- (NSColor *) _colorForAppearance: (NSAppearance *) appearance {
    NSColor *color = [self resolvedColor];
    if (color == self)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ %@: -resolvedColor returned itself", [self class], _colorName];
    return color;
}

- (NSString *) description {
    NSColor *color = [self resolvedColor];
    return [NSString stringWithFormat: @"<%@ name: %@ resolved: %@>", [self class], _colorName,
            color == self ? @"itself" : (id)color];
}

// Follows a subclass's -colorSpace, which its -getComponents: fills.
- (NSInteger) numberOfComponents {
    return [[self colorSpace] numberOfColorComponents] + 1;
}

@end
