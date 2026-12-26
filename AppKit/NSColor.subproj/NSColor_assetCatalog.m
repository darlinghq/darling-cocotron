/*
 * Copyright (C) 2026 Darling Developers
 */
#import "NSAssetCatalog.h"
#import <AppKit/NSAppearance.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColor_catalog.h>

// NSColor_dynamic.m
@interface NSColor_dynamic : NSColor
+ (NSColor *) _colorWithName: (NSColorName) name light: (NSColor *) light dark: (NSColor *) dark;
@end

@interface NSColor (NSAssetCatalog)
+ (NSColor *) _colorNamedInAssetCatalog: (NSString *) name bundle: (NSBundle *) bundle;
@end

@implementation NSColor (NSAssetCatalog)

// A color with one stored value is a catalog color of the bundle; one with default and dark values follows
// the appearance it is used with.
+ (NSColor *) _colorNamedInAssetCatalog: (NSString *) name bundle: (NSBundle *) bundle {
    NSColor *normal = nil, *dark = nil;
    if (![[NSAssetCatalog catalogForBundle: bundle] getColorNamed: name light: &normal dark: &dark])
        return nil;

    if (dark != nil)
        return [NSColor_dynamic _colorWithName: name light: normal dark: dark];

    NSString *identifier = [(bundle ? bundle : [NSBundle mainBundle]) bundleIdentifier];
    NSString *catalogName = [@"$assets-" stringByAppendingString: identifier ? identifier : @""];
    return [NSColor_catalog colorWithCatalogName: catalogName colorName: name color: normal];
}

@end
