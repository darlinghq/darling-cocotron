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

#import <AppKit/NSTintConfiguration.h>
#import <AppKit/NSColor.h>

enum {
    TintKindDefault = 0,
    TintKindMonochrome = 1,
    TintKindPreferredColor = 2,
    TintKindFixedColor = 3,
};

// Public API (macOS 11, NSTintConfiguration.h). The header does not say how the objects encode; QUIRK, inference
// tier: the archive holds the kind and the color under the keys "NSKind" and "NSBaseColor". Instances are
// immutable, so -copy answers the receiver. The default configuration's equivalent color is the Accent Color; the
// monochrome one cannot be represented by a color (nil). QUIRK: Darling has no user Accent Color setting, so a
// preferred color behaves as with Multicolor and answers its base color.
// Test: tests/appkit-tint-configuration.m
@implementation NSTintConfiguration

@synthesize baseTintColor = _baseColor;

+ (BOOL) supportsSecureCoding {
    return YES;
}

+ (NSTintConfiguration *) configurationOfKind: (NSInteger) kind color: (NSColor *) color {
    if ((kind == TintKindPreferredColor || kind == TintKindFixedColor) && color == nil)
        // Observed on macOS 26.7.3 (black-box probe, both constructors): a nil color raises
        // NSInternalInconsistencyException. Test: tests/appkit-tint-configuration.m
        [NSException raise: NSInternalInconsistencyException format: @"a tint configuration needs a non-nil color"];

    NSTintConfiguration *configuration = [[self alloc] init];

    configuration->_kind = kind;
    configuration->_baseColor = [color copy];
    return [configuration autorelease];
}

// The two shared configurations are made when the class is first used (+initialize runs once, and the ppc slice has
// no Blocks for dispatch_once).
static NSTintConfiguration *defaultConfiguration;
static NSTintConfiguration *monochromeConfiguration;

+ (void) initialize {
    if (self == [NSTintConfiguration class]) {
        defaultConfiguration = [[self configurationOfKind: TintKindDefault color: nil] retain];
        monochromeConfiguration = [[self configurationOfKind: TintKindMonochrome color: nil] retain];
    }
}

+ (NSTintConfiguration *) defaultTintConfiguration {
    return defaultConfiguration;
}

+ (NSTintConfiguration *) monochromeTintConfiguration {
    return monochromeConfiguration;
}

+ (instancetype) tintConfigurationWithPreferredColor: (NSColor *) color {
    return [self configurationOfKind: TintKindPreferredColor color: color];
}

+ (instancetype) tintConfigurationWithFixedColor: (NSColor *) color {
    return [self configurationOfKind: TintKindFixedColor color: color];
}

- (void) dealloc {
    [_baseColor release];
    [super dealloc];
}

- (NSColor *) equivalentContentTintColor {
    if (_kind == TintKindDefault)
        return [NSColor controlAccentColor];
    if (_kind == TintKindMonochrome)
        return nil;
    return _baseColor;
}

- (BOOL) adaptsToUserAccentColor {
    return _kind == TintKindDefault || _kind == TintKindPreferredColor;
}

- (id) copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    if ((self = [super init]) == nil)
        return nil;
    if (![coder allowsKeyedCoding]) {
        [self release];
        return nil;
    }
    NSInteger kind = [coder decodeIntegerForKey: @"NSKind"];
    NSColor *color = [coder decodeObjectOfClass: [NSColor class] forKey: @"NSBaseColor"];
    BOOL colored = kind == TintKindPreferredColor || kind == TintKindFixedColor;

    if (kind < TintKindDefault || kind > TintKindFixedColor || colored != (color != nil)) {
        if ([coder respondsToSelector: @selector(failWithError:)])
            [(id) coder failWithError: [NSError errorWithDomain: NSCocoaErrorDomain
                                                           code: NSCoderReadCorruptError
                                                       userInfo: [NSDictionary dictionaryWithObject: @"The tint configuration archive holds an unknown kind or lacks its color."
                                                                                              forKey: NSLocalizedDescriptionKey]]];
        [self release];
        return nil;
    }
    if (kind == TintKindDefault || kind == TintKindMonochrome) {
        [self release];
        return [(kind == TintKindDefault ? [NSTintConfiguration defaultTintConfiguration] : [NSTintConfiguration monochromeTintConfiguration]) retain];
    }
    _kind = kind;
    _baseColor = [color retain];
    return self;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if (![coder allowsKeyedCoding])
        return;
    [coder encodeInteger: _kind forKey: @"NSKind"];
    if (_baseColor != nil)
        [coder encodeObject: _baseColor forKey: @"NSBaseColor"];
}

- (BOOL) isEqual: (id) other {
    if (other == self)
        return YES;
    if (![other isKindOfClass: [NSTintConfiguration class]])
        return NO;

    NSTintConfiguration *tint = other;

    return tint->_kind == _kind && (tint->_baseColor == _baseColor || [tint->_baseColor isEqual: _baseColor]);
}

- (NSUInteger) hash {
    return (NSUInteger) _kind ^ [_baseColor hash];
}

@end
