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

@interface NSColor (NSAppKitPrivate)
- (NSColor *) _resolvedColor;
@end

@implementation NSDynamicNamedColor

- (instancetype) initWithName: (NSColorName) name {
    _dynamicName = [name copy];
    return self;
}

- (void) dealloc {
    [_dynamicName release];
    [super dealloc];
}

// Observed (Xcode's _DVTDynamicColor) to override -resolvedColor; the base has no value to give.
- (NSColor *) resolvedColor {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSLog(@"%@ does not override -resolvedColor", [self class]);
    });
    return nil;
}

- (NSColor *) _resolvedColor {
    return [[self resolvedColor] _resolvedColor];
}

// The color every primitive forwards to; fails where the subclass gives none.
- (NSColor *) _requiredColor {
    NSColor *color = [self _resolvedColor];
    if (color == nil)
        [NSException raise: NSInternalInconsistencyException
                    format: @"%@ %@: -resolvedColor returned nil", [self class], _dynamicName];
    return color;
}

- (NSColorType) type {
    return NSColorTypeCatalog;
}

- (NSColorName) colorNameComponent {
    return _dynamicName;
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ name: %@ resolved: %@>", [self class], _dynamicName, [self resolvedColor]];
}

- (NSColorSpaceName) colorSpaceName {
    return [[self _requiredColor] colorSpaceName];
}

- (NSColorSpace *) colorSpace {
    return [[self _requiredColor] colorSpace];
}

- (NSInteger) numberOfComponents {
    return [[self _requiredColor] numberOfComponents];
}

- (void) getComponents: (CGFloat *) components {
    [[self _requiredColor] getComponents: components];
}

- (void) getWhite: (CGFloat *) white alpha: (CGFloat *) alpha {
    [[self _requiredColor] getWhite: white alpha: alpha];
}

- (void) getRed: (CGFloat *) red green: (CGFloat *) green blue: (CGFloat *) blue alpha: (CGFloat *) alpha {
    [[self _requiredColor] getRed: red green: green blue: blue alpha: alpha];
}

- (void) getHue: (CGFloat *) hue
        saturation: (CGFloat *) saturation
        brightness: (CGFloat *) brightness
             alpha: (CGFloat *) alpha
{
    [[self _requiredColor] getHue: hue saturation: saturation brightness: brightness alpha: alpha];
}

- (void) getCyan: (CGFloat *) cyan
         magenta: (CGFloat *) magenta
          yellow: (CGFloat *) yellow
           black: (CGFloat *) black
           alpha: (CGFloat *) alpha
{
    [[self _requiredColor] getCyan: cyan magenta: magenta yellow: yellow black: black alpha: alpha];
}

- (CGFloat) alphaComponent {
    return [[self _requiredColor] alphaComponent];
}

- (NSImage *) patternImage {
    return [[self _requiredColor] patternImage];
}

- (CGColorRef) CGColor {
    return [[self _requiredColor] CGColor];
}

- (NSColor *) colorWithAlphaComponent: (CGFloat) alpha {
    return [[self _requiredColor] colorWithAlphaComponent: alpha];
}

- (NSColor *) colorUsingColorSpace: (NSColorSpace *) space {
    return [[self _requiredColor] colorUsingColorSpace: space];
}

- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) colorSpace {
    return [[self _requiredColor] colorUsingColorSpaceName: colorSpace];
}

- (NSColor *) colorUsingColorSpaceName: (NSColorSpaceName) colorSpace device: (NSDictionary<NSString *, id> *) device {
    return [[self _requiredColor] colorUsingColorSpaceName: colorSpace device: device];
}

- (void) set {
    [[self _requiredColor] set];
}

- (void) setFill {
    [[self _requiredColor] setFill];
}

- (void) setStroke {
    [[self _requiredColor] setStroke];
}

@end
