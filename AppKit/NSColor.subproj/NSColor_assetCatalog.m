/*
 * Copyright (C) 2026 Darling Developers
 */
#import "NSAssetCatalog.h"
#import <AppKit/NSAppearance.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColor_catalog.h>
#import <AppKit/NSColorSpace.h>
#import <objc/runtime.h>

@interface NSColorSpace (NSAssetCatalogPrivate)
+ (NSColorSpace *) _colorSpaceWithCGName: (CFStringRef) name;
@end

@interface NSColor (NSAssetCatalog)
+ (NSColor *) _colorNamedInAssetCatalog: (NSString *) name bundle: (NSBundle *) bundle;
@end

// The color of a system color name stored in a catalog (labelColor, systemPinkColor, ...): the class method of
// that name, if NSColor has a getter of that kind. The name comes from the file, so only a method that takes no
// argument, is named like a color getter and returns an NSColor is called.
static NSColor *systemColorNamed(NSString *name) {
    if (![name hasSuffix: @"Color"])
        return nil;
    Method method = class_getClassMethod([NSColor class], NSSelectorFromString(name));
    if (method == NULL || method_getNumberOfArguments(method) != 2)
        return nil;
    char *returnType = method_copyReturnType(method);
    BOOL returnsObject = returnType != NULL && strcmp(returnType, "@") == 0;
    free(returnType);
    if (!returnsObject)
        return nil;
    id color = [NSColor performSelector: method_getName(method)];
    return [color isKindOfClass: [NSColor class]] ? color : nil;
}

static NSColor *colorInSpace(CFStringRef spaceName, double *c, NSInteger count) {
    CGFloat components[4];
    for (NSInteger i = 0; i < count; i++)
        components[i] = c[i];
    return [NSColor colorWithColorSpace: [NSColorSpace _colorSpaceWithCGName: spaceName] components: components count: count];
}

// Logged once per name: a drawing app asks for its colors over and over.
static void noteMissingSystemColor(NSString *name) {
    static NSMutableSet *noted = nil;
    @synchronized([NSAssetCatalogColor class]) {
        if (noted == nil)
            noted = [[NSMutableSet alloc] init];
        if ([noted containsObject: name])
            return;
        [noted addObject: name];
    }
    NSLog(@"AppKit: asset catalog: the system color %@ does not exist; using the color stored with it", name);
}

// A value that refers to a system color gives that color; the color stored in the value is then only the
// fallback for a name that NSColor does not have.
static NSColor *colorFromCatalogValue(NSAssetCatalogColor *value) {
    double *c = value->components;

    if (value->systemColorName != nil) {
        NSColor *system = systemColorNamed(value->systemColorName);
        if (system != nil)
            return system;
        noteMissingSystemColor(value->systemColorName);
    }

    switch (value->colorSpace) {
    case NSAssetCatalogColorSpaceDisplayP3:
        return [NSColor colorWithDisplayP3Red: c[0] green: c[1] blue: c[2] alpha: c[3]];
    case NSAssetCatalogColorSpaceGrayGamma22:
        // Calibrated spaces: AppKit's color conversions don't handle the space +colorWithSRGBRed: tags colors with.
        return [NSColor colorWithCalibratedWhite: c[0] alpha: c[1]];
    case NSAssetCatalogColorSpaceExtendedSRGB:
        return colorInSpace(kCGColorSpaceExtendedSRGB, c, 4);
    case NSAssetCatalogColorSpaceExtendedLinearSRGB:
        return colorInSpace(kCGColorSpaceExtendedLinearSRGB, c, 4);
    case NSAssetCatalogColorSpaceExtendedGray:
        return colorInSpace(kCGColorSpaceExtendedGray, c, 2);
    default:
        return [NSColor colorWithCalibratedRed: c[0] green: c[1] blue: c[2] alpha: c[3]];
    }
}

@implementation NSColor (NSAssetCatalog)

// A color with one stored value is a catalog color of the bundle; one with default and dark values follows
// the appearance it is used with.
+ (NSColor *) _colorNamedInAssetCatalog: (NSString *) name bundle: (NSBundle *) bundle {
    NSArray *values = [[NSAssetCatalog catalogForBundle: bundle] colorsNamed: name];
    if ([values count] == 0)
        return nil;

    NSColor *normal = colorFromCatalogValue([values objectAtIndex: 0]);
    if ([values count] > 1) {
        NSColor *dark = colorFromCatalogValue([values objectAtIndex: 1]);
        return [NSColor colorWithName: name
                      dynamicProvider: ^NSColor *(NSAppearance *appearance) {
                          NSAppearanceName best = [appearance bestMatchFromAppearancesWithNames:
                                  [NSArray arrayWithObjects: NSAppearanceNameAqua, NSAppearanceNameDarkAqua, nil]];
                          return [best isEqualToString: NSAppearanceNameDarkAqua] ? dark : normal;
                      }];
    }

    NSString *identifier = [(bundle ? bundle : [NSBundle mainBundle]) bundleIdentifier];
    NSString *catalogName = [@"$assets-" stringByAppendingString: identifier ? identifier : @""];
    return [NSColor_catalog colorWithCatalogName: catalogName colorName: name color: normal];
}

@end
