/*
 * Copyright (C) 2026 Darling Developers
 */
#import "NSAssetCatalog.h"
#import "NSSVGRenderer.h"
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSColorSpace.h>
#import <AppKit/NSCustomImageRep.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPDFImageRep.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// The catalog is read by CoreUI (CUICatalog), which AppKit is built on, as on macOS. The ppc slice has no CoreUI:
// no PowerPC application has an asset catalog (actool came with Xcode 5).
#ifndef __ppc__
#import <CoreUI/CUICatalog.h>
#import <CoreUI/CUINamedColor.h>
#import <CoreUI/CUINamedData.h>
#import <CoreUI/CUINamedImage.h>
#import <CoreUI/CUINamedVectorGlyph.h>
#import <CoreUI/CUINamedVectorPDFImage.h>
#import <CoreUI/CUINamedVectorSVGImage.h>
#endif /* __ppc__ */

enum { MaxImageSide = 16384 };

@interface NSColorSpace (NSAssetCatalogPrivate)
+ (NSColorSpace *) _colorSpaceWithCGName: (CFStringRef) name;
@end

#ifndef __ppc__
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

// Logged once per name: a drawing app asks for its colors over and over.
static void noteMissingSystemColor(NSString *name) {
    static NSMutableSet *noted = nil;
    @synchronized([NSAssetCatalog class]) {
        if (noted == nil)
            noted = [[NSMutableSet alloc] init];
        if ([noted containsObject: name])
            return;
        [noted addObject: name];
    }
    NSLog(@"AppKit: asset catalog: the system color %@ does not exist; using the color stored with it", name);
}

#endif /* __ppc__ */

@implementation NSAssetCatalog

#ifndef __ppc__

static NSColor *colorInSpace(CFStringRef spaceName, const CGFloat *c, NSInteger count) {
    return [NSColor colorWithColorSpace: [NSColorSpace _colorSpaceWithCGName: spaceName] components: c count: count];
}

// A value that refers to a system color gives that color; the color stored in the value is then only the
// fallback for a name that NSColor does not have.
static NSColor *colorFromNamedColor(CUINamedColor *value) {
    if ([value systemColorName] != nil) {
        NSColor *system = systemColorNamed([value systemColorName]);
        if (system != nil)
            return system;
        noteMissingSystemColor([value systemColorName]);
    }

    CGColorRef cgColor = [value cgColor];
    CFStringRef space = CGColorSpaceCopyName(CGColorGetColorSpace(cgColor));
    const CGFloat *c = CGColorGetComponents(cgColor);
    size_t count = CGColorGetNumberOfComponents(cgColor);
    NSColor *color = nil;
    if (space != NULL && CFEqual(space, kCGColorSpaceDisplayP3) && count == 4)
        color = [NSColor colorWithDisplayP3Red: c[0] green: c[1] blue: c[2] alpha: c[3]];
    else if (space != NULL && CFEqual(space, kCGColorSpaceGenericGrayGamma2_2) && count == 2)
        // Calibrated spaces: AppKit's color conversions don't handle the space +colorWithSRGBRed: tags colors with.
        color = [NSColor colorWithCalibratedWhite: c[0] alpha: c[1]];
    else if (space != NULL && (CFEqual(space, kCGColorSpaceExtendedSRGB) || CFEqual(space, kCGColorSpaceExtendedLinearSRGB) ||
                               CFEqual(space, kCGColorSpaceExtendedGray)))
        color = colorInSpace(space, c, count);
    else if (count == 4)
        color = [NSColor colorWithCalibratedRed: c[0] green: c[1] blue: c[2] alpha: c[3]];
    if (space != NULL)
        CFRelease(space);
    return color;
}

// The appearances to ask the catalog for, in turn: its appearance of the kind (light or dark), if it has one, then
// the default appearance (CoreUI does not fall back from one to the other). A variant for the light appearance is
// preferred over the one for any appearance in light appearances, and the one for any appearance serves the dark
// ones when there is no dark variant (observed on macOS 26.7.3, test tests/appkit-asset-catalog-appearance.m).
// Increased contrast variants are not chosen: macOS does not choose them either unless the user increases the
// contrast, which is not followed yet.
- (NSArray *) _appearancesForDark: (BOOL) dark {
    NSArray *listed = [_catalog appearanceNames];
    NSArray *names = dark ? [NSArray arrayWithObjects: @"NSAppearanceNameDarkAqua", @"UIAppearanceDark", nil]
                          : [NSArray arrayWithObjects: @"NSAppearanceNameAqua", @"UIAppearanceLight", nil];
    for (NSString *name in names)
        if ([listed containsObject: name])
            return [NSArray arrayWithObjects: name, @"", nil];
    // (a name the catalog does not list asks for the default appearance)
    return [NSArray arrayWithObject: @""];
}

- (CUINamedColor *) _colorNamed: (NSString *) name dark: (BOOL) dark {
    for (NSString *appearance in [self _appearancesForDark: dark]) {
        CUINamedColor *color = [_catalog colorWithName: name displayGamut: 0 deviceIdiom: 0 appearanceName: appearance];
        if (color != nil)
            return color;
    }
    return nil;
}

- (BOOL) getColorNamed: (NSString *) name light: (NSColor **) light dark: (NSColor **) dark {
    if (name == nil)
        return NO;
    CUINamedColor *forLight = [self _colorNamed: name dark: NO];
    if (forLight == nil)
        return NO;
    CUINamedColor *forDark = [self _colorNamed: name dark: YES];
    *light = colorFromNamedColor(forLight);
    *dark = forDark != nil && ![[forDark appearance] isEqualToString: [forLight appearance]] ? colorFromNamedColor(forDark)
                                                                                              : nil;
    return *light != nil;
}

// The renditions of the image set for the light or the dark appearances: a bitmap for each scale the set has, and
// the vector rendition of a set that keeps its vector data.
- (NSArray *) _renditionsNamed: (NSString *) name dark: (BOOL) dark {
    NSArray *appearances = [self _appearancesForDark: dark];
    NSMutableArray *renditions = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (int scale = 1; scale <= 3; scale++) {
        for (NSString *appearance in appearances) {
            CUINamedImage *image = [_catalog imageWithName: name scaleFactor: scale deviceIdiom: 0 appearanceName: appearance];
            if (image == nil)
                continue;
            NSString *key = [NSString stringWithFormat: @"%@|%g|%@", [image renditionName], [image scale], [image appearance]];
            if (![seen containsObject: key]) {
                [seen addObject: key];
                [renditions addObject: image];
            }
            break;
        }
    }
    for (NSString *appearance in appearances) {
        CUINamedVectorImage *vector = [_catalog namedVectorImageWithName: name scaleFactor: 1 displayGamut: 0
                                                         layoutDirection: 0 appearanceName: appearance];
        if (vector != nil) {
            [renditions insertObject: vector atIndex: 0];
            break;
        }
    }
    return renditions;
}

- (NSImageRep *) _representation: (CUINamedLookup *) rendition {
    if ([rendition isKindOfClass: [CUINamedImage class]]) {
        CUINamedImage *bitmap = (CUINamedImage *) rendition;
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage: [bitmap image]] autorelease];
        [rep setSize: NSMakeSize([bitmap size].width, [bitmap size].height)];
        return rep;
    }
    if ([rendition isKindOfClass: [CUINamedVectorPDFImage class]])
        return [NSPDFImageRep imageRepWithData: [(CUINamedVectorPDFImage *) rendition _pdfData]];
    if ([rendition isKindOfClass: [CUINamedVectorSVGImage class]]) {
        CUINamedVectorSVGImage *svg = (CUINamedVectorSVGImage *) rendition;
        return NSRenderSVGData([svg _svgData], NSMakeSize([svg size].width, [svg size].height), [svg scale]);
    }
    return nil;
}

static BOOL isTemplate(CUINamedLookup *rendition) {
    return [rendition respondsToSelector: @selector(isTemplate)] && [(CUINamedImage *) rendition isTemplate];
}

// The stretchable parts of a sliced image.
static void setSlicing(NSImage *image, CUINamedLookup *rendition) {
    if (![rendition isKindOfClass: [CUINamedImage class]] || ![(CUINamedImage *) rendition hasSliceInformation])
        return;
    CUIEdgeInsets insets = [(CUINamedImage *) rendition edgeInsets];
    [image setCapInsets: NSEdgeInsetsMake(insets.top, insets.left, insets.bottom, insets.right)];
    [image setResizingMode: [(CUINamedImage *) rendition resizingMode] == CUIImageResizingModeTile
                                    ? NSImageResizingModeTile
                                    : NSImageResizingModeStretch];
}

- (NSImage *) imageNamed: (NSString *) name {
    if (name == nil)
        return nil;
    NSImage *symbol = [self symbolImageNamed: name pointSize: 0 weight: 0 scale: 0];
    if (symbol != nil)
        return symbol;

    // The renditions for the light appearances and for the dark ones. macOS chooses the appearance before the
    // scale.
    NSArray *light = [self _renditionsNamed: name dark: NO];
    NSArray *dark = [self _renditionsNamed: name dark: YES];
    NSSet *lightAppearances = [NSSet setWithArray: [light valueForKey: @"appearance"]];
    BOOL distinct = [dark count] > 0 && ![[NSSet setWithArray: [dark valueForKey: @"appearance"]] isEqualToSet: lightAppearances];

    NSImage *image = nil;
    BOOL template = NO;
    for (int appearance = 0; appearance < (distinct ? 2 : 1); appearance++) {
        for (CUINamedLookup *rendition in appearance ? dark : light) {
            NSImageRep *rep = [self _representation: rendition];
            if (rep == nil)
                continue;
            if (distinct)
                [rep _setCatalogDarkAppearance: appearance != 0];
            if (image == nil) {
                image = [[[NSImage alloc] initWithSize: [rep size]] autorelease];
                setSlicing(image, rendition);
            }
            [image addRepresentation: rep];
            if (isTemplate(rendition))
                template = YES;
        }
    }
    [image setTemplate: template];
    return image;
}

// A custom symbol is an image set of vector glyph renditions: one SVG per glyph weight (1 ultralight to 9
// black) and glyph size (1 small, 2 medium, 3 large). Each SVG is normalized to a nominal point size of 13: its
// viewBox is the size in points of the symbol's content at 13 points, which is how a symbol's own metrics are
// stored in the catalog.
// Observed on macOS 26.7.3 with catalogs that actool compiled from custom symbol sets (black-box, through
// +imageNamed: and -imageWithSymbolConfiguration:): the image of such a set is a template whose size depends on
// the configuration, 13 points, the regular weight and the medium scale when there is none.
//  - The content is the viewBox of the weight and scale's rendition, scaled by the point size over 13.
//  - Each side of the image adds one point of padding for every 14.6 points of point size, rounded to the
//    nearest whole number, so the padding is 2 at 13 points and 4 at 22; the content is centred. The content
//    size is rounded up to whole points before the padding is added. (Fit to 612 measurements of integral
//    point sizes from 4 to 96; three of them are one point larger on macOS than this gives.)
//  - The weight is the glyph weight nearest to the requested one; the scale picks the glyph size, small,
//    medium or large, and a symbol without that size uses the nearest one it has (CoreUI picks them).
//  - A custom symbol is a template whatever the set's rendering intent.
// Not modelled: a symbol that has margin guides gets no horizontal padding on macOS, which is not visible in
// the catalog's renditions, and the alignment rect.
// Test: tests/appkit-nsimage-symbol-name-catalog-actool.m
static BOOL svgViewBoxSize(NSData *svg, NSSize *size) {
    const char *at = memmem([svg bytes], [svg length], "viewBox=\"", 9);
    if (at == NULL)
        return NO;
    at += 9;
    size_t room = [svg length] - (size_t) (at - (const char *) [svg bytes]);
    char text[96];
    size_t length = room < sizeof(text) - 1 ? room : sizeof(text) - 1;
    memcpy(text, at, length);
    text[length] = 0;
    double x, y, w, h;
    if (sscanf(text, "%lf %lf %lf %lf", &x, &y, &w, &h) != 4 || !isfinite(w) || !isfinite(h) || w <= 0 || h <= 0)
        return NO;
    *size = NSMakeSize(w, h);
    return YES;
}

// The glyph weight (1 ultralight to 9 black) nearest to a font weight, an exact tie going to the heavier.
static NSInteger glyphWeightForFontWeight(CGFloat weight) {
    static const double weights[9] = { -0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62 };
    NSInteger chosen = 4;
    volatile double nearest = INFINITY;
    for (int w = 1; w <= 9; w++) {
        // Stored to a double so that the comparison does not depend on the extended precision of the i386 FPU.
        volatile double distance = fabs(weights[w - 1] - (isfinite(weight) ? (double) weight : 0));
        if (distance <= nearest) {
            chosen = w;
            nearest = distance;
        }
    }
    return chosen;
}

- (NSImage *) symbolImageNamed: (NSString *) name pointSize: (CGFloat) pointSize weight: (CGFloat) weight
                         scale: (NSInteger) symbolScale {
    if (name == nil)
        return nil;
    CGFloat points = isfinite(pointSize) && pointSize > 0 ? pointSize : 13;
    CUINamedVectorGlyph *glyph = [_catalog namedVectorGlyphWithName: name scaleFactor: 2 deviceIdiom: 0
                                                    layoutDirection: 0
                                                          glyphSize: symbolScale >= 1 && symbolScale <= 3 ? symbolScale : 2
                                                        glyphWeight: glyphWeightForFontWeight(weight)
                                                     glyphPointSize: points
                                                     appearanceName: @""];
    NSData *svg = [glyph _svgData];
    NSSize nominal;
    if (svg == nil || !svgViewBoxSize(svg, &nominal))
        return nil;

    CGFloat contentWidth = nominal.width * points / 13, contentHeight = nominal.height * points / 13;
    CGFloat padding = 2 * floor(points / 14.61 + 0.5);
    NSSize size = NSMakeSize(ceil(contentWidth - 1e-6) + padding, ceil(contentHeight - 1e-6) + padding);
    if (size.width > MaxImageSide || size.height > MaxImageSide)
        return nil;
    NSBitmapImageRep *content = NSRenderSVGSymbolData(svg, NSMakeSize(contentWidth, contentHeight), 2.0);
    if (content == nil)
        return nil;

    NSRect inside = NSMakeRect((size.width - contentWidth) / 2, (size.height - contentHeight) / 2, contentWidth, contentHeight);
#if __BLOCKS__
    NSCustomImageRep *rep = [[[NSCustomImageRep alloc] initWithSize: size flipped: NO
                                                     drawingHandler: ^BOOL(NSRect rect) {
        [content drawInRect: NSMakeRect(rect.origin.x + inside.origin.x * rect.size.width / size.width,
                                        rect.origin.y + inside.origin.y * rect.size.height / size.height,
                                        inside.size.width * rect.size.width / size.width,
                                        inside.size.height * rect.size.height / size.height)];
        return YES;
    }] autorelease];
#else
    // without Blocks the padded symbol is drawn once, at the scale the content was rendered at
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                      pixelsWide: (NSInteger) (size.width * 2)
                                                                      pixelsHigh: (NSInteger) (size.height * 2)
                                                                   bitsPerSample: 8
                                                                 samplesPerPixel: 4
                                                                        hasAlpha: YES
                                                                        isPlanar: NO
                                                                  colorSpaceName: NSCalibratedRGBColorSpace
                                                                     bytesPerRow: 0
                                                                    bitsPerPixel: 0] autorelease];
    [rep setSize: size];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: [NSGraphicsContext graphicsContextWithBitmapImageRep: rep]];
    [content drawInRect: inside];
    [NSGraphicsContext restoreGraphicsState];
#endif
    NSImage *image = [[[NSImage alloc] initWithSize: size] autorelease];
    [image addRepresentation: rep];
    [image setTemplate: YES];
    [image _setCatalogSymbolSource: self name: name];
    return image;
}

- (NSData *) dataNamed: (NSString *) name typeIdentifier: (NSString **) outTypeIdentifier {
    CUINamedData *data = [_catalog dataWithName: name];
    if (data == nil)
        return nil;
    if (outTypeIdentifier != NULL)
        *outTypeIdentifier = [data utiType];
    return [data data];
}

+ (NSAssetCatalog *) catalogForBundle: (NSBundle *) bundle {
    static NSMutableDictionary *catalogs = nil;
    CUICatalog *catalog = [CUICatalog defaultUICatalogForBundle: bundle ? bundle : [NSBundle mainBundle]];
    if (catalog == nil)
        return nil;
    @synchronized([NSAssetCatalog class]) {
        if (catalogs == nil)
            catalogs = [[NSMutableDictionary alloc] init];
        NSValue *key = [NSValue valueWithNonretainedObject: catalog];
        NSAssetCatalog *result = [catalogs objectForKey: key];
        if (result == nil) {
            result = [[[self alloc] init] autorelease];
            result->_catalog = [catalog retain];
            [catalogs setObject: result forKey: key];
        }
        return result;
    }
}

- (void) dealloc {
    [_catalog release];
    [super dealloc];
}

#else /* __ppc__ */

+ (NSAssetCatalog *) catalogForBundle: (NSBundle *) bundle {
    return nil;
}

- (BOOL) getColorNamed: (NSString *) name light: (NSColor **) light dark: (NSColor **) dark {
    return NO;
}

- (NSImage *) imageNamed: (NSString *) name {
    return nil;
}

- (NSImage *) symbolImageNamed: (NSString *) name pointSize: (CGFloat) pointSize weight: (CGFloat) weight
                         scale: (NSInteger) symbolScale {
    return nil;
}

- (NSData *) dataNamed: (NSString *) name typeIdentifier: (NSString **) outTypeIdentifier {
    return nil;
}

#endif /* __ppc__ */

@end
