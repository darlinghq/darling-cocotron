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

#import <AppKit/NSDynamicNamedColor.h>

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

// What NSColor_dynamic's primitives, archiving and alpha variant all resolve through; fails where the
// subclass gives no color.
- (NSColor *) _resolvedColor {
    NSColor *color = [self resolvedColor];
    if (color == nil || color == self)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ %@: -resolvedColor returned %@", [self class], _colorName, color ? @"itself" : @"nil"];
    return [color _resolvedColor];
}

- (NSColor *) _colorForAppearance: (NSAppearance *) appearance {
    return [self resolvedColor];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ name: %@ resolved: %@>", [self class], _colorName, [self resolvedColor]];
}

// The list NSColor_dynamic archives under.
- (NSColorListName) catalogNameComponent {
    return @"#$customDynamic";
}

// Follows a subclass's -colorSpace, which its -getComponents: fills.
- (NSInteger) numberOfComponents {
    return [[self colorSpace] numberOfColorComponents] + 1;
}

@end
