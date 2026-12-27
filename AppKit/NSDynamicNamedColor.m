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

@implementation NSDynamicNamedColor

- (instancetype) initWithName: (NSColorName) name {
    return [self initWithName: name function: NULL argument: nil];
}

// Observed (Xcode's _DVTDynamicColor) to override -resolvedColor; the base has no value to give.
- (NSColor *) resolvedColor {
    // logged once; no Block, because the ppc slice is built without them
    static int logged;
    if (__sync_bool_compare_and_swap(&logged, 0, 1))
        NSLog(@"%@ does not override -resolvedColor", [self class]);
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

// QUIRK: the color has no components of its own: -numberOfComponents and -getComponents: raise
// NSInvalidArgumentException as for every catalog color, also when a subclass overrides -colorSpace, and
// -catalogNameComponent of a subclass that does not name a list is nil. -colorUsingColorSpace:, the -getRed: family
// and -CGColor go through the resolved color. Not documented. Evidence: black-box observation on macOS 26.7.3 and
// Mojave 10.14.4 (tier 2), a subclass overriding -resolvedColor and -colorSpace (mac-probes p1788, p1788b).
// Test: tests/appkit-dynamic-named-color.m (test_quirk_components_raise_like_a_catalog_color)
- (NSColorListName) catalogNameComponent {
    return nil;
}

- (void) _raiseComponentsNotValid: (const char *) selector {
    [NSException raise: NSInvalidArgumentException
                format: @"%s needs the color to be converted to a component color space first (catalog %@, color %@)",
                        selector, [self catalogNameComponent], _colorName];
}

- (NSInteger) numberOfComponents {
    [self _raiseComponentsNotValid: "-numberOfComponents"];
    return 0;
}

- (void) getComponents: (CGFloat *) components {
    [self _raiseComponentsNotValid: "-getComponents:"];
}

@end
