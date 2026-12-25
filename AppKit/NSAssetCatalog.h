/*
 * Copyright (C) 2026 Darling Developers
 *
 * How AppKit loads named assets from the compiled asset catalog (Assets.car) of a bundle: through CoreUI's
 * CUICatalog, which reads the catalog. Here its renditions become AppKit objects.
 */
#import <Foundation/Foundation.h>
#import <AppKit/NSImage.h>

@class NSColor;

@interface NSAssetCatalog : NSObject {
    id _catalog; // CUICatalog
}

// The catalog Assets.car in the bundle (the main bundle if nil), opened once per file; nil if the bundle has none
// or it cannot be read.
+ (NSAssetCatalog *) catalogForBundle: (NSBundle *) bundle;

// The values of the named color: the one for the light appearances, and the one for the dark ones if the catalog
// has a value for them that is not the light one (nil otherwise). NO if the catalog has no color of that name.
- (BOOL) getColorNamed: (NSString *) name light: (NSColor **) light dark: (NSColor **) dark;

// A new image of the named image set: a bitmap representation for each scale
// (and the PDF when the set keeps its vector data). nil if the catalog has no
// image of that name or none of its renditions can be read.
- (NSImage *) imageNamed: (NSString *) name;

// The named custom symbol (an image set of vector glyphs) sized as macOS sizes it for the point size (0 for the
// default, 13), glyph weight (an NSFontWeight) and symbol scale (an NSImageSymbolScale, 0 for medium). The
// image is a template. nil if the catalog has no symbol of that name.
- (NSImage *) symbolImageNamed: (NSString *) name pointSize: (CGFloat) pointSize weight: (CGFloat) weight
                         scale: (NSInteger) symbolScale;

// The raw bytes and UTI of the named data asset.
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
