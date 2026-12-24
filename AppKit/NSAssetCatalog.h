/*
 * Copyright (C) 2026 Darling Developers
 *
 * Private reader for compiled asset catalogs (Assets.car), shared by the AppKit
 * classes that load named assets from a bundle.
 */
#import <Foundation/Foundation.h>
#import <AppKit/NSImage.h>

// The color space a catalog color is stored in. The numbers are the codes a catalog stores.
typedef NS_ENUM(NSUInteger, NSAssetCatalogColorSpace) {
    NSAssetCatalogColorSpaceSRGB = 1,
    NSAssetCatalogColorSpaceGrayGamma22 = 2,
    NSAssetCatalogColorSpaceDisplayP3 = 3,
    NSAssetCatalogColorSpaceExtendedSRGB = 4,
    NSAssetCatalogColorSpaceExtendedLinearSRGB = 5,
    NSAssetCatalogColorSpaceExtendedGray = 6,
};

// One stored value of a named color: the one for the light appearances, or
// the one for the dark ones. A value that refers to a system color (a class
// method of NSColor, such as labelColor) names it and also carries the color
// that name had when the catalog was compiled, in the components.
@interface NSAssetCatalogColor : NSObject {
@public
    NSAssetCatalogColorSpace colorSpace;
    BOOL dark;
    NSUInteger componentCount;
    double components[4];
    NSString *systemColorName; // nil unless the value refers to a system color
}
@end

@class NSImage;

@interface NSAssetCatalog : NSObject {
    NSDictionary *_colors; // name -> NSArray of NSAssetCatalogColor
    NSData *_data;
    // Built on the first image lookup: name -> identifier, identifier -> NSArray of renditions,
    // and the decoded packed images (rendition key -> NSData of RGBA pixels).
    NSDictionary *_identifiers;
    NSDictionary *_renditions;
    NSMutableDictionary *_packedImages;
}

// The catalog Assets.car in the bundle (the main bundle if nil), parsed once
// per file; nil if the bundle has none.
+ (NSAssetCatalog *) catalogForBundle: (NSBundle *) bundle;

// The stored values of the named color: at most one for the light appearances
// and one for the dark ones, the light one first. nil if the catalog has no color of that name.
- (NSArray *) colorsNamed: (NSString *) name;

// A new image of the named image set: a bitmap representation for each scale
// (and the PDF when the set keeps its vector data). nil if the catalog has no
// image of that name or none of its renditions can be read.
- (NSImage *) imageNamed: (NSString *) name;

// The named custom symbol (an image set of vector glyphs) sized as macOS sizes it for the point size (0 for the
// default, 13), glyph weight (an NSFontWeight) and symbol scale (an NSImageSymbolScale, 0 for medium). The
// image is a template. nil if the catalog has no symbol of that name.
- (NSImage *) symbolImageNamed: (NSString *) name pointSize: (CGFloat) pointSize weight: (CGFloat) weight
                         scale: (NSInteger) symbolScale;

// The raw bytes and UTI of the named data asset (layout 1000 / pixel format 'DATA').
// nil if the catalog has no data asset of that name or its rendition cannot be read.
- (NSData *) dataNamed: (NSString *) name typeIdentifier: (NSString **) outTypeIdentifier;

@end

// Marks a representation of an image set as the one for the dark appearance, or for the others (implemented in
// NSImage.m); NSImage draws the ones for the appearance it is drawn in.
@interface NSImageRep (NSAssetCatalogAppearance)
- (void) _setCatalogDarkAppearance: (BOOL) dark;
@end

// Set on the image of a custom symbol, so that a symbol configuration is applied by sizing the symbol again from
// the catalog (implemented in NSImage.m).
@interface NSImage (NSAssetCatalogSymbol)
- (void) _setCatalogSymbolSource: (NSAssetCatalog *) catalog name: (NSString *) name;
@end
