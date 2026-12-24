/*
 * Copyright (C) 2026 Darling Developers
 */
#import "NSAssetCatalog.h"
#import "NSSVGRenderer.h"
#import <AppKit/NSBitmapImageRep.h>
#import <AppKit/NSCustomImageRep.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSPDFImageRep.h>
#ifndef __ppc__ // no libcompression (OS X 10.11) in the ppc slice
#include <compression.h>
#endif /* __ppc__ */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// A compiled asset catalog is a BOM store: a big-endian header, a block index,
// named variables and B-trees. In it, FACETKEYS maps asset names to attribute
// lists (attribute 17 is the rendition identifier), KEYFORMAT lists the
// attribute order of rendition keys, APPEARANCEKEYS names appearance values,
// and RENDITIONS maps keys to "CTSI" renditions. A color rendition (layout
// 1009) carries a "COLR" record: a tag, a version, a word of which the low byte is the color space and the other
// bytes are flags (so far 0 or 1), the component count and the components as little-endian doubles. Color space codes 1 to 6 are sRGB,
// gray (gamma 2.2, two components), Display P3, extended sRGB, extended linear sRGB and extended gray (two
// components). The flags are 1 for a color that refers to a system color: the record then ends with a second
// record of the same kind (a tag, a version of 1, a name length and the name, such as "labelColor"), and the components
// are the sRGB value the name had when the catalog was compiled.
// Layout reference: the BSD-licensed libbom/libcar format headers of xcbuild; the color space codes, the flag
// and the trailing name were established from catalogs compiled from our own inputs
// (tests/fixtures/assetcatalog/Assets-colorspaces.car, whose inputs are tests/fixtures/assetcatalog/colorspaces.xcassets).
//
// Image renditions, as found in catalogs that actool compiled from our own
// images (tests/fixtures/assetcatalog):
//  - The rendition header gives flags (bits 3-4: 1 for a template image), the
//    pixel size, the scale times 100 and the pixel format: "ARGB" (premultiplied
//    BGRA bytes), "GA8 " (premultiplied gray and alpha bytes), "RGB5" (lossy compression: 16 bits, 5 each of
//    red, green and blue from the top, no alpha) or "PDF ".
//  - A bitmap rendition's data is a "MLEC" record: a version, the compression
//    and a length (or, when the data is in "KCBC" chunks, their count). Chunks
//    have a 20 byte header ending in the row count and the compressed length.
//    The pixels are rows of a stride that is the decoded length over the height.
//  - Compression 11 is "deepmap2", described at its decoder below.
//  - Compression 4 is LZFSE. Compression 1 is a run-length encoding: three
//    words (a format code, the width, the height), the offset of each row's
//    runs, and the runs: a word count, with the top bit set for a run of one
//    pixel value repeated, clear for that many pixel values.
//  - Small images are packed into shared "ZZZZPackedAsset" renditions (layout
//    1004); an image's own rendition (layout 1003) then has a link record
//    (TLV 1010, starting with the bytes "KLNI") with the frame within the
//    packed image (bottom-left origin) and the attribute/value pairs of the
//    packed rendition's key.
//  - A PDF rendition (layout 9) holds the PDF in a "DWAR" record after a flags
//    word and a length.

enum {
    AttributeAppearance = 7,
    AttributeScale = 12,
    AttributeIdentifier = 17,
    AttributeDisplayGamut = 24,
    AttributeGlyphWeight = 26,
    AttributeGlyphSize = 27,
    RenditionLayoutPDF = 9,
    RenditionLayoutData = 1000,
    RenditionLayoutInternalLink = 1003,
    RenditionLayoutPackedImage = 1004,
    RenditionLayoutColor = 1009,
    TLVSlices = 1001,
    TLVUTI = 1005,
    TLVInternalLink = 1010,
    CompressionNone = 0,
    CompressionRunLength = 1,
    CompressionLZFSE = 4,
    CompressionDeepmap2 = 11,
    PixelFormatARGB = 0x41524742,
    PixelFormatGA8 = 0x47413820,
    PixelFormatRGB5 = 0x52474235,
    PixelFormatPDF = 0x50444620,
    PixelFormatSVG = 0x53564720,
    PixelFormatJPEG = 0x4a504547,
    PixelFormatDATA = 0x44415441,
    MaxImageSide = 16384,
    RenditionHeaderSize = 184,
    MaxTreeDepth = 32,
};

typedef struct {
    const uint8_t *bytes;
    size_t length;
} Span;

typedef struct {
    Span file;
    Span index;
    uint32_t blockCount;
} BOMStore;

static uint32_t be32(const uint8_t *p) {
    return ((uint32_t) p[0] << 24) | ((uint32_t) p[1] << 16) | ((uint32_t) p[2] << 8) | p[3];
}

static uint16_t le16(const uint8_t *p) {
    return (uint16_t) (p[0] | (p[1] << 8));
}

static uint32_t le32(const uint8_t *p) {
    return (uint32_t) p[0] | ((uint32_t) p[1] << 8) | ((uint32_t) p[2] << 16) | ((uint32_t) p[3] << 24);
}

static double leDouble(const uint8_t *p) {
    uint64_t bits = 0;
    for (int i = 7; i >= 0; i--)
        bits = (bits << 8) | p[i];
    double value;
    memcpy(&value, &bits, sizeof(value));
    return value;
}

static BOOL spanWithin(Span outer, size_t offset, size_t length, Span *out) {
    if (offset > outer.length || length > outer.length - offset)
        return NO;
    out->bytes = outer.bytes + offset;
    out->length = length;
    return YES;
}

static BOOL spanFrom(Span outer, size_t offset, Span *out) {
    return offset <= outer.length && spanWithin(outer, offset, outer.length - offset, out);
}

static BOOL bomOpen(Span file, BOMStore *bom) {
    Span index;
    if (file.length < 32 || memcmp(file.bytes, "BOMStore", 8) != 0)
        return NO;
    if (!spanWithin(file, be32(file.bytes + 16), be32(file.bytes + 20), &index) || index.length < 4)
        return NO;
    bom->file = file;
    bom->index = index;
    bom->blockCount = be32(index.bytes);
    if (bom->blockCount > (index.length - 4) / 8)
        bom->blockCount = (uint32_t) ((index.length - 4) / 8);
    return YES;
}

static BOOL bomBlock(const BOMStore *bom, uint32_t number, Span *out) {
    if (number >= bom->blockCount)
        return NO;
    const uint8_t *entry = bom->index.bytes + 4 + 8 * (size_t) number;
    return spanWithin(bom->file, be32(entry), be32(entry + 4), out);
}

static BOOL bomVariable(const BOMStore *bom, const char *name, Span *out) {
    Span vars;
    if (!spanFrom(bom->file, be32(bom->file.bytes + 24), &vars) || vars.length < 4)
        return NO;
    uint32_t count = be32(vars.bytes);
    size_t position = 4, nameLength = strlen(name);
    for (uint32_t i = 0; i < count && position + 5 <= vars.length; i++) {
        uint32_t block = be32(vars.bytes + position);
        size_t length = vars.bytes[position + 4];
        if (position + 5 + length > vars.length)
            return NO;
        if (length == nameLength && memcmp(vars.bytes + position + 5, name, length) == 0)
            return bomBlock(bom, block, out);
        position += 5 + length;
    }
    return NO;
}

typedef void (*LeafHandler)(Span key, Span value, void *context);

// Calls the handler for every entry of a tree's leaves, in order: down the first child of each inner node to
// the first leaf, then along the leaves' forward links. An inner node's own count is not used. A chain that loops
// or runs through overlapping blocks is cut off: a walk makes at most as many leaf visits as the store has blocks,
// and reads at most one entry per 8 bytes of the file, which a well-formed tree stays under.
static void bomWalk(const BOMStore *bom, uint32_t node, LeafHandler handler, void *context) {
    Span n;
    for (int depth = 0;; depth++) {
        if (depth > MaxTreeDepth || !bomBlock(bom, node, &n) || n.length < 12)
            return;
        if ((n.bytes[0] << 8 | n.bytes[1]) != 0)
            break;
        if (n.length < 20)
            return;
        node = be32(n.bytes + 12);
    }
    size_t budget = bom->file.length / 8;
    for (uint32_t visits = 0; visits < bom->blockCount && budget > 0; visits++) {
        size_t count = n.bytes[2] << 8 | n.bytes[3];
        if (count > (n.length - 12) / 8)
            count = (n.length - 12) / 8;
        if (count > budget)
            count = budget;
        budget -= count;
        for (size_t i = 0; i < count; i++) {
            const uint8_t *entry = n.bytes + 12 + 8 * i;
            Span key, value;
            if (bomBlock(bom, be32(entry + 4), &key) && bomBlock(bom, be32(entry), &value))
                handler(key, value, context);
        }
        uint32_t forward = be32(n.bytes + 4);
        if (forward == 0 || !bomBlock(bom, forward, &n) || n.length < 12 || (n.bytes[0] << 8 | n.bytes[1]) == 0)
            return;
    }
}

static BOOL bomTree(const BOMStore *bom, const char *name, LeafHandler handler, void *context) {
    Span tree;
    if (!bomVariable(bom, name, &tree) || tree.length < 12 || memcmp(tree.bytes, "tree", 4) != 0)
        return NO;
    bomWalk(bom, be32(tree.bytes + 8), handler, context);
    return YES;
}


@implementation NSAssetCatalogColor
- (void) dealloc {
    [systemColorName release];
    [super dealloc];
}
@end

// A record this reader does not decode leaves a color with only such records not found (nil), like an absent name.
// Logged once per (color space code, flags, component count) as stored; no meaning is attached to an unknown one.
static void noteSkippedColorRecord(uint32_t space, uint32_t flags, uint32_t count) {
    static NSMutableSet *noted = nil;
    NSNumber *kind = [NSNumber numberWithUnsignedLongLong: ((unsigned long long) (space | flags << 8) << 32) | count];
    @synchronized([NSAssetCatalogColor class]) {
        if (noted == nil)
            noted = [[NSMutableSet alloc] init];
        if ([noted containsObject: kind])
            return;
        [noted addObject: kind];
    }
    NSLog(@"AppKit: asset catalog: a color record with color space code %u, flags %u and %u components is not supported; "
           "a named color with only such records is not found",
          space, flags, count);
}

enum { ColorFlagSystemReference = 1 };

// The name of the system color that a record ends with (see the layout above); nil if the trailer is malformed
// (a tag or version other than the ones seen, no name, a name past the end or with a NUL in it).
static NSString *systemColorNameOfRecord(Span trailer) {
    if (trailer.length < 12 || memcmp(trailer.bytes, "RLOC", 4) != 0 || le32(trailer.bytes + 4) != 1)
        return nil;
    size_t length = le32(trailer.bytes + 8);
    if (length == 0 || length > trailer.length - 12 || memchr(trailer.bytes + 12, 0, length) != NULL)
        return nil;
    return [[[NSString alloc] initWithBytes: trailer.bytes + 12 length: length encoding: NSUTF8StringEncoding] autorelease];
}

static NSAssetCatalogColor *colorFromRecord(Span record, BOOL dark) {
    if (record.length < 16 || memcmp(record.bytes, "RLOC", 4) != 0)
        return nil;
    uint32_t space = le32(record.bytes + 8) & 0xff;
    uint32_t flags = (le32(record.bytes + 8) >> 8) & 0xffffff;
    uint32_t count = le32(record.bytes + 12);
    if (count == 0 || count > 4 || count > (record.length - 16) / 8)
        return nil;
    BOOL gray = space == NSAssetCatalogColorSpaceGrayGamma22 || space == NSAssetCatalogColorSpaceExtendedGray;
    BOOL rgb = space == NSAssetCatalogColorSpaceSRGB || space == NSAssetCatalogColorSpaceDisplayP3 ||
               space == NSAssetCatalogColorSpaceExtendedSRGB || space == NSAssetCatalogColorSpaceExtendedLinearSRGB;
    NSString *systemName = nil;
    if (flags == ColorFlagSystemReference) {
        Span trailer;
        if (spanFrom(record, 16 + 8 * (size_t) count, &trailer))
            systemName = systemColorNameOfRecord(trailer);
    }
    BOOL shapeKnown = gray ? count == 2 : (rgb && count == 4);
    BOOL flagsKnown = flags == 0 || (flags == ColorFlagSystemReference && systemName != nil);
    if (!shapeKnown || !flagsKnown) {
        noteSkippedColorRecord(space, flags, count);
        return nil;
    }

    NSAssetCatalogColor *color = [[[NSAssetCatalogColor alloc] init] autorelease];
    color->colorSpace = space;
    color->dark = dark;
    color->componentCount = count;
    color->systemColorName = [systemName copy];
    for (uint32_t i = 0; i < count; i++)
        color->components[i] = leDouble(record.bytes + 16 + 8 * i);
    return color;
}

// What the name of an appearance value (APPEARANCEKEYS) says it is for. A variant for the light appearance is
// preferred over the one for any appearance in light appearances, and the one for any appearance serves the dark
// ones when there is no dark variant (observed on macOS 26.7.3, test tests/appkit-asset-catalog-appearance.m).
// Increased contrast variants are not chosen: macOS does not choose them either unless the user increases the
// contrast, which this reader does not follow yet.
typedef enum {
    AppearanceAny,
    AppearanceLight,
    AppearanceDark,
    AppearanceHighContrast,
} AppearanceClass;

// value -> NSNumber of its AppearanceClass; values that are not listed are for any appearance.
static void appearanceLeaf(Span key, Span value, void *context) {
    if (value.length < 2 || key.length == 0)
        return;
    NSString *name = [[[NSString alloc] initWithBytes: key.bytes length: key.length encoding: NSUTF8StringEncoding] autorelease];
    AppearanceClass appearance = AppearanceAny;
    if ([name rangeOfString: @"Accessibility"].location != NSNotFound ||
        [name rangeOfString: @"HighContrast"].location != NSNotFound)
        appearance = AppearanceHighContrast;
    else if ([name rangeOfString: @"Dark"].location != NSNotFound)
        appearance = AppearanceDark;
    else if ([name rangeOfString: @"Aqua"].location != NSNotFound || [name rangeOfString: @"Light"].location != NSNotFound)
        appearance = AppearanceLight;
    [(NSMutableDictionary *) context setObject: [NSNumber numberWithInt: appearance]
                                        forKey: [NSNumber numberWithUnsignedShort: le16(value.bytes)]];
}

static NSDictionary *appearanceClasses(const BOMStore *bom) {
    NSMutableDictionary *classes = [NSMutableDictionary dictionary];
    bomTree(bom, "APPEARANCEKEYS", appearanceLeaf, classes);
    return classes;
}

static AppearanceClass appearanceClass(NSDictionary *classes, uint16_t value) {
    return [[classes objectForKey: [NSNumber numberWithUnsignedShort: value]] intValue];
}

// name -> NSArray of NSAssetCatalogColor (empty if the file isn't a readable catalog).
// the light appearances' value first
static NSInteger compareDefaultFirst(id a, id b, void *context) {
    BOOL darkA = ((NSAssetCatalogColor *) a)->dark, darkB = ((NSAssetCatalogColor *) b)->dark;
    return darkA == darkB ? NSOrderedSame : (darkA ? NSOrderedDescending : NSOrderedAscending);
}

// What the leaves of the trees fill in while the catalog's colors are read.
struct ColorParse {
    NSDictionary *appearances;
    NSMutableDictionary *byIdentifier;
    NSMutableDictionary *ranks;
    NSMutableDictionary *colors;
    long appearanceSlot, identifierSlot, gamutSlot;
};

static void colorRenditionLeaf(Span key, Span value, void *context) {
    struct ColorParse *p = context;
    size_t slots = key.length / 2;
    if ((size_t) p->identifierSlot >= slots || value.length < RenditionHeaderSize || memcmp(value.bytes, "ISTC", 4) != 0 ||
        le16(value.bytes + 36) != RenditionLayoutColor)
        return;
    Span record;
    if (!spanFrom(value, RenditionHeaderSize + (size_t) le32(value.bytes + 168), &record))
        return;
    AppearanceClass appearance = AppearanceAny;
    if (p->appearanceSlot >= 0 && (size_t) p->appearanceSlot < slots)
        appearance = appearanceClass(p->appearances, le16(key.bytes + 2 * p->appearanceSlot));
    if (appearance == AppearanceHighContrast)
        return;
    BOOL dark = appearance == AppearanceDark;
    NSAssetCatalogColor *color = colorFromRecord(record, dark);
    if (color == nil)
        return;
    uint16_t gamut = (p->gamutSlot >= 0 && (size_t) p->gamutSlot < slots) ? le16(key.bytes + 2 * p->gamutSlot) : 0;
    NSNumber *identifier = [NSNumber numberWithUnsignedShort: le16(key.bytes + 2 * p->identifierSlot)];
    NSMutableArray *values = [p->byIdentifier objectForKey: identifier];
    if (values == nil) {
        values = [NSMutableArray array];
        [p->byIdentifier setObject: values forKey: identifier];
    }
    // Of the values for one of the two, the light appearance's own before any's, then the standard gamut.
    unsigned rank = (appearance == AppearanceAny ? 0x10000 : 0) + gamut;
    NSNumber *variant = [NSNumber numberWithUnsignedLong: (unsigned long) [identifier unsignedShortValue] * 2 + dark];
    for (NSUInteger i = 0; i < [values count]; i++) {
        if (((NSAssetCatalogColor *) [values objectAtIndex: i])->dark != dark)
            continue;
        if (rank < [[p->ranks objectForKey: variant] unsignedIntValue]) {
            [values replaceObjectAtIndex: i withObject: color];
            [p->ranks setObject: [NSNumber numberWithUnsignedInt: rank] forKey: variant];
        }
        return;
    }
    [values addObject: color];
    [p->ranks setObject: [NSNumber numberWithUnsignedInt: rank] forKey: variant];
}

static void colorFacetLeaf(Span key, Span value, void *context) {
    struct ColorParse *p = context;
    if (value.length < 6)
        return;
    size_t count = le16(value.bytes + 4);
    if (count > (value.length - 6) / 4)
        return;
    for (size_t i = 0; i < count; i++) {
        const uint8_t *pair = value.bytes + 6 + 4 * i;
        if (le16(pair) != AttributeIdentifier)
            continue;
        NSArray *values = [p->byIdentifier objectForKey: [NSNumber numberWithUnsignedShort: le16(pair + 2)]];
        NSString *name = [[[NSString alloc] initWithBytes: key.bytes length: key.length encoding: NSUTF8StringEncoding] autorelease];
        if ([values count] == 0 || name == nil)
            continue;
        // The default appearance's value first.
        NSArray *sorted = [values sortedArrayUsingFunction: compareDefaultFirst context: NULL];
        [p->colors setObject: sorted forKey: name];
    }
}

static NSDictionary *parseCatalogColors(NSData *data) {
    BOMStore bom;
    NSMutableDictionary *colors = [NSMutableDictionary dictionary];
    if (!bomOpen((Span) { [data bytes], [data length] }, &bom))
        return colors;

    Span keyFormat;
    if (!bomVariable(&bom, "KEYFORMAT", &keyFormat) || keyFormat.length < 12 || memcmp(keyFormat.bytes, "tmfk", 4) != 0)
        return colors;
    uint32_t attributeCount = le32(keyFormat.bytes + 8);
    if (attributeCount > (keyFormat.length - 12) / 4)
        return colors;
    long appearanceSlot = -1, identifierSlot = -1, gamutSlot = -1;
    for (uint32_t i = 0; i < attributeCount; i++) {
        uint32_t attribute = le32(keyFormat.bytes + 12 + 4 * i);
        if (attribute == AttributeAppearance) appearanceSlot = i;
        if (attribute == AttributeIdentifier) identifierSlot = i;
        if (attribute == AttributeDisplayGamut) gamutSlot = i;
    }
    if (identifierSlot < 0)
        return colors;

    // identifier -> [light value, dark value]; where a catalog has several gamut variants of one appearance the
    // standard gamut wins.
    struct ColorParse parse = {appearanceClasses(&bom), [NSMutableDictionary dictionary], [NSMutableDictionary dictionary],
                               colors, appearanceSlot, identifierSlot, gamutSlot};
    bomTree(&bom, "RENDITIONS", colorRenditionLeaf, &parse);

    bomTree(&bom, "FACETKEYS", colorFacetLeaf, &parse);
    return colors;
}

// Decodes an LZFSE stream; the size of the decoded data, 0 on failure. The ppc slice has no libcompression (OS X
// 10.11) and cannot read compressed renditions.
static size_t decodeLZFSE(void *destination, size_t capacity, const void *source, size_t length) {
#ifndef __ppc__
    return compression_decode_buffer(destination, capacity, source, length, NULL, COMPRESSION_LZFSE);
#else
    return 0;
#endif /* __ppc__ */
}

// The SVG document of a vector rendition's payload: plain text, or LZFSE compressed ("bvx").
static NSData *svgDocument(Span payload) {
    if (payload.length >= 4 && memcmp(payload.bytes, "bvx", 3) == 0) {
        size_t expected = payload.length >= 8 ? le32(payload.bytes + 4) : 0;
        if (expected == 0 || expected > 16 * 1024 * 1024)
            expected = 65536;
        NSMutableData *decoded = [NSMutableData dataWithLength: expected];
        size_t produced = decodeLZFSE([decoded mutableBytes], expected, payload.bytes, payload.length);
        if (produced == 0)
            return nil;
        [decoded setLength: produced];
        return decoded;
    }
    return [NSData dataWithBytes: payload.bytes length: payload.length];
}

// One rendition of an image: its key (attribute values in KEYFORMAT order) and value.
@interface NSAssetCatalogRendition : NSObject {
@public
    Span key;
    Span value;
}
@end

static NSInteger compareRenditionSizes(id a, id b, void *context) {
    uint32_t sa = le32(((NSAssetCatalogRendition *) a)->value.bytes + 20);
    uint32_t sb = le32(((NSAssetCatalogRendition *) b)->value.bytes + 20);
    return sa < sb ? NSOrderedAscending : sa > sb ? NSOrderedDescending : NSOrderedSame;
}

@implementation NSAssetCatalogRendition
@end

typedef struct {
    long slots[32]; // attribute -> key slot, -1 if absent
} KeyFormat;

static BOOL readKeyFormat(const BOMStore *bom, KeyFormat *format) {
    Span keyFormat;
    for (int i = 0; i < 32; i++)
        format->slots[i] = -1;
    if (!bomVariable(bom, "KEYFORMAT", &keyFormat) || keyFormat.length < 12 || memcmp(keyFormat.bytes, "tmfk", 4) != 0)
        return NO;
    uint32_t count = le32(keyFormat.bytes + 8);
    if (count > (keyFormat.length - 12) / 4)
        return NO;
    for (uint32_t i = 0; i < count; i++) {
        uint32_t attribute = le32(keyFormat.bytes + 12 + 4 * i);
        if (attribute < 32)
            format->slots[attribute] = i;
    }
    return YES;
}

static uint16_t keyAttribute(const KeyFormat *format, Span key, unsigned attribute) {
    long slot = attribute < 32 ? format->slots[attribute] : -1;
    if (slot < 0 || (size_t) slot >= key.length / 2)
        return 0;
    return le16(key.bytes + 2 * slot);
}

// The TLV entry of the given tag in a rendition, between the header and the data.
static BOOL renditionTLV(Span rendition, uint32_t tag, Span *out) {
    Span tlv;
    if (!spanWithin(rendition, RenditionHeaderSize, le32(rendition.bytes + 168), &tlv))
        return NO;
    size_t position = 0;
    while (position + 8 <= tlv.length) {
        uint32_t entryTag = le32(tlv.bytes + position), length = le32(tlv.bytes + position + 4);
        if (length > tlv.length - position - 8)
            return NO;
        if (entryTag == tag)
            return spanWithin(tlv, position + 8, length, out);
        position += 8 + length;
    }
    return NO;
}

static BOOL renditionData(Span rendition, Span *out) {
    Span tlv;
    if (!spanWithin(rendition, RenditionHeaderSize, le32(rendition.bytes + 168), &tlv))
        return NO;
    return spanFrom(rendition, RenditionHeaderSize + tlv.length, out);
}

static size_t bytesPerPixel(uint32_t pixelFormat) {
    return pixelFormat == PixelFormatARGB ? 4 : pixelFormat == PixelFormatGA8 || pixelFormat == PixelFormatRGB5 ? 2 : 0;
}

// Run-length encoded rows into rows of width * pixelSize bytes.
static NSMutableData *decodeRunLength(Span data, size_t pixelSize, uint32_t width, uint32_t height) {
    if (data.length < 12 || le32(data.bytes + 4) != width || le32(data.bytes + 8) != height ||
        (size_t) height > (data.length - 12) / 4)
        return nil;
    size_t stride = (size_t) width * pixelSize;
    NSMutableData *result = [NSMutableData dataWithLength: stride * height];
    uint8_t *pixels = [result mutableBytes];
    for (uint32_t row = 0; row < height; row++) {
        size_t position = le32(data.bytes + 12 + 4 * (size_t) row);
        uint8_t *out = pixels + stride * row;
        size_t filled = 0;
        while (filled < width) {
            if (position + 4 > data.length)
                return nil;
            uint32_t word = le32(data.bytes + position);
            size_t count = word & 0x7fffffff;
            BOOL repeat = (word & 0x80000000) != 0;
            position += 4;
            if (count == 0 || count > width - filled)
                return nil;
            size_t length = repeat ? pixelSize : count * pixelSize;
            if (position + length > data.length)
                return nil;
            if (repeat) {
                for (size_t i = 0; i < count; i++)
                    memcpy(out + (filled + i) * pixelSize, data.bytes + position, pixelSize);
            } else {
                memcpy(out + filled * pixelSize, data.bytes + position, length);
            }
            position += length;
            filled += count;
        }
    }
    return result;
}

static BOOL appendLZFSE(NSMutableData *output, Span input, size_t expected) {
    if (expected == 0 || expected > (size_t) MaxImageSide * MaxImageSide * 4)
        return NO;
    size_t start = [output length];
    [output setLength: start + expected];
    size_t produced = decodeLZFSE((uint8_t *) [output mutableBytes] + start, expected, input.bytes, input.length);
    [output setLength: start + produced];
    return produced > 0;
}

// The "deepmap2" compression (11), as actool writes it for recent deployment targets. A block is a header of
// four words (a version, the bytes per pixel, a length, zero), "dmp2", a mode byte, a byte 1, a byte 10, the
// bytes per pixel, and the width and a row count (16 bits each), then:
//  1: the pixels as they are;
//  2: bands of rows, each a length and a stream holding the band's prediction residuals (the row count is the
//     height of a band, the last one shorter);
//  3: a length and a stream of the pixels;
//  4: the number of colors and the bytes of each (16 bits each), the colors, a length and a stream of one index
//     per pixel.
// A large image's data is in "KCBC" chunks, each with the rows it covers, top first, and its own block.
// A stream is LZFSE, or bare LZVN without the block header that names the two sizes (small data).
//
// The data of a mode 2 band is, for n pixels and h rows: n alpha bytes, h row filter types, then the high bytes
// and then the low bytes of the residuals, one (GA) or three (color) per pixel, padded to a multiple of 16
// bytes. A residual's low bit is its sign and the other bits its magnitude. A color pixel's three values are a
// luma Y, an orange chroma Co and a green chroma Cg, of the premultiplied color: G = Y + Cg,
// R = Y - Cg - Co, B = Y - Cg + Co. A value is its residual added to a prediction from the values of the pixels
// to the left (a), above (b) and above left (c), by the row's filter: 0 none; 1 a or b, a if the luma of b is
// at least as close to that of c as the luma of a is; 2 a; 3 b; 4 the mean of a and b rounded up (C division).
// The first pixel of a row is predicted from b, except by filters 0 and 2, which predict zero.
// Established black-box, from catalogs that actool compiled from our own images
// (fixtures/assetcatalog/make-xcassets-deepmap2.py and make-xcassets-deepmap2-predicted.py) and the pixels
// macOS 26.7.3 draws for them.
// Test: tests/appkit-asset-catalog-deepmap2-predicted.m
enum {
    DeepmapRaw = 1,
    DeepmapPredicted = 2,
    DeepmapCompressed = 3,
    DeepmapPalette = 4,
    DeepmapHeaderSize = 28,
};

static uint8_t clampByte(int value) {
    return value < 0 ? 0 : value > 255 ? 255 : value;
}

// Appends the pixels of one band of residuals, raw, of rows rows of width pixels.
static BOOL appendPredictedBand(NSMutableData *output, const uint8_t *raw, size_t pixelSize, uint32_t width,
                                uint32_t rows) {
    size_t channels = pixelSize == 4 ? 3 : 1;
    size_t count = (size_t) width * rows;
    const uint8_t *alpha = raw, *filters = raw + count;
    const uint8_t *high = filters + rows, *low = high + channels * count;
    // The values of the row above and of the current one.
    NSMutableData *lines = [NSMutableData dataWithLength: 2 * (size_t) width * channels * sizeof(int)];
    int *above = [lines mutableBytes], *current = above + (size_t) width * channels;
    size_t start = [output length];
    [output setLength: start + count * pixelSize];
    uint8_t *out = (uint8_t *) [output mutableBytes] + start;

    for (uint32_t row = 0; row < rows; row++) {
        uint8_t filter = filters[row];
        if (filter > 4)
            return NO;
        for (uint32_t column = 0; column < width; column++) {
            size_t pixel = (size_t) row * width + column;
            int *value = current + (size_t) column * channels;
            const int *a = value - channels, *b = above + (size_t) column * channels, *c = b - channels;
            // (the row above the first one is all zero)
            BOOL takeLeft = filter == 1 && column > 0 && abs(b[0] - c[0]) <= abs(a[0] - c[0]);
            for (size_t k = 0; k < channels; k++) {
                int prediction = 0;
                if (filter == 2)
                    prediction = column > 0 ? a[k] : 0;
                else if (filter != 0 && column == 0)
                    prediction = b[k];
                else if (filter == 1)
                    prediction = takeLeft ? a[k] : b[k];
                else if (filter == 3)
                    prediction = b[k];
                else if (filter == 4)
                    prediction = (a[k] + b[k] + 1) / 2;
                size_t i = pixel * channels + k;
                int code = low[i] | (high[i] << 8);
                value[k] = prediction + ((code & 1) ? -(code >> 1) : code >> 1);
                // Far outside what a byte channel needs: damaged data, and the sums could overflow.
                if (value[k] < -1024 || value[k] > 1024)
                    return NO;
            }
            uint8_t *target = out + pixel * pixelSize;
            if (channels == 3) {
                int y = value[0], co = value[1], cg = value[2];
                target[0] = clampByte(y - cg + co);
                target[1] = clampByte(y + cg);
                target[2] = clampByte(y - cg - co);
                target[3] = alpha[pixel];
            } else {
                target[0] = clampByte(value[0]);
                target[1] = alpha[pixel];
            }
        }
        int *swap = above;
        above = current;
        current = swap;
    }
    return YES;
}

// The stream that follows its length at offset in the block; *offset is moved past it.
static BOOL deepmapStream(Span block, size_t *offset, Span *out) {
    Span length;
    if (!spanWithin(block, *offset, 4, &length) || !spanWithin(block, *offset + 4, le32(length.bytes), out))
        return NO;
    *offset += 4 + out->length;
    return YES;
}

// Appends the expected bytes of a stream; NO if it holds another number.
static BOOL appendDeepmapStream(NSMutableData *output, Span stream, size_t expected) {
    if (expected == 0 || expected > (size_t) MaxImageSide * MaxImageSide * 4 || stream.length > UINT32_MAX)
        return NO;
    size_t start = [output length];
    if (stream.length >= 4 && memcmp(stream.bytes, "bvx", 3) == 0)
        return appendLZFSE(output, stream, expected) && [output length] - start == expected;
    uint32_t sizes[2] = { (uint32_t) expected, (uint32_t) stream.length };
    uint8_t header[12] = { 'b', 'v', 'x', 'n' };
    for (int i = 0; i < 8; i++)
        header[4 + i] = sizes[i / 4] >> (8 * (i % 4));
    NSMutableData *block = [NSMutableData dataWithBytes: header length: sizeof(header)];
    [block appendBytes: stream.bytes length: stream.length];
    [block appendBytes: "bvx$" length: 4];
    Span wrapped = { [block bytes], [block length] };
    return appendLZFSE(output, wrapped, expected) && [output length] - start == expected;
}

// Appends the pixels of one deepmap2 block, rows rows of width pixels.
static BOOL appendDeepmapBlock(NSMutableData *output, Span block, size_t pixelSize, uint32_t width, uint32_t rows) {
    if (block.length < DeepmapHeaderSize || memcmp(block.bytes + 16, "dmp2", 4) != 0 || block.bytes[23] != pixelSize ||
        le16(block.bytes + 24) != width || rows == 0)
        return NO;
    uint8_t mode = block.bytes[20];
    size_t count = (size_t) width * rows, offset = DeepmapHeaderSize, start = [output length];
    Span stream;
    if (mode == DeepmapRaw) {
        if (!spanWithin(block, offset, count * pixelSize, &stream))
            return NO;
        [output appendBytes: stream.bytes length: stream.length];
        return YES;
    }
    if (mode == DeepmapCompressed)
        return deepmapStream(block, &offset, &stream) && appendDeepmapStream(output, stream, count * pixelSize);
    if (mode == DeepmapPredicted) {
        uint32_t bandRows = le16(block.bytes + 26);
        if (bandRows == 0)
            return NO;
        for (uint32_t done = 0; done < rows;) {
            uint32_t these = MIN(bandRows, rows - done);
            size_t length = these + (size_t) width * these * (pixelSize == 4 ? 7 : 3);
            length = (length + 15) & ~(size_t) 15;
            NSMutableData *raw = [NSMutableData data];
            if (!deepmapStream(block, &offset, &stream) || !appendDeepmapStream(raw, stream, length) ||
                !appendPredictedBand(output, [raw bytes], pixelSize, width, these))
                return NO;
            done += these;
        }
        return YES;
    }
    Span header, palette;
    if (mode != DeepmapPalette || !spanWithin(block, offset, 4, &header))
        return NO;
    size_t colors = le16(header.bytes), colorSize = le16(header.bytes + 2);
    offset += 4;
    if (colorSize != pixelSize || colors == 0 || colors > 256 || !spanWithin(block, offset, colors * colorSize, &palette))
        return NO;
    offset += palette.length;
    NSMutableData *indices = [NSMutableData data];
    if (!deepmapStream(block, &offset, &stream) || !appendDeepmapStream(indices, stream, count))
        return NO;
    [output setLength: start + count * pixelSize];
    const uint8_t *index = [indices bytes];
    uint8_t *out = (uint8_t *) [output mutableBytes] + start;
    for (size_t i = 0; i < count; i++) {
        if (index[i] >= colors)
            return NO;
        memcpy(out + i * pixelSize, palette.bytes + index[i] * colorSize, pixelSize);
    }
    return YES;
}

// The pixels of a deepmap2 rendition: one block, or a block per "KCBC" chunk.
static NSMutableData *decodeDeepmap(Span body, uint32_t chunkCount, size_t pixelSize, uint32_t width,
                                    uint32_t height) {
    NSMutableData *pixels = [NSMutableData data];
    if (body.length >= 4 && memcmp(body.bytes, "KCBC", 4) == 0) {
        size_t position = 0;
        uint32_t done = 0;
        for (uint32_t i = 0; i < chunkCount; i++) {
            Span chunk;
            if (!spanWithin(body, position, 20, &chunk) || memcmp(chunk.bytes, "KCBC", 4) != 0)
                return nil;
            uint32_t rows = le32(chunk.bytes + 12), length = le32(chunk.bytes + 16);
            if (rows > height - done || !spanWithin(body, position + 20, length, &chunk) ||
                !appendDeepmapBlock(pixels, chunk, pixelSize, width, rows))
                return nil;
            done += rows;
            position += 20 + length;
        }
        return done == height ? pixels : nil;
    }
    return appendDeepmapBlock(pixels, body, pixelSize, width, height) ? pixels : nil;
}

// The pixels of a bitmap rendition, rows top first, and their stride; nil if
// the rendition is not a bitmap this reader understands.
static NSData *decodeBitmapPixels(Span rendition, size_t *strideOut) {
    uint32_t width = le32(rendition.bytes + 12), height = le32(rendition.bytes + 16);
    size_t pixelSize = bytesPerPixel(le32(rendition.bytes + 24));
    Span data;
    if (pixelSize == 0 || width == 0 || height == 0 || width > MaxImageSide || height > MaxImageSide ||
        !renditionData(rendition, &data) || data.length < 16 || memcmp(data.bytes, "MLEC", 4) != 0)
        return nil;
    uint32_t compression = le32(data.bytes + 8), lengthOrCount = le32(data.bytes + 12);
    Span body;
    spanFrom(data, 16, &body);
    // Generous room for row padding: a stride rounded up to 64 bytes.
    size_t bound = ((size_t) width * pixelSize + 63) / 64 * 64 * height;

    NSMutableData *pixels = nil;
    if (compression == CompressionRunLength) {
        pixels = decodeRunLength(body, pixelSize, width, height);
    } else if (compression == CompressionLZFSE || compression == CompressionNone) {
        pixels = [NSMutableData data];
        if (body.length >= 4 && memcmp(body.bytes, "KCBC", 4) == 0) {
            size_t position = 0;
            for (uint32_t i = 0; i < lengthOrCount; i++) {
                Span chunk;
                if (!spanWithin(body, position, 20, &chunk) || memcmp(chunk.bytes, "KCBC", 4) != 0)
                    return nil;
                uint32_t length = le32(chunk.bytes + 16);
                if (!spanWithin(body, position + 20, length, &chunk))
                    return nil;
                if (compression == CompressionNone)
                    [pixels appendBytes: chunk.bytes length: chunk.length];
                else if (!appendLZFSE(pixels, chunk, bound - [pixels length]))
                    return nil;
                position += 20 + length;
            }
        } else {
            Span stream;
            if (!spanWithin(body, 0, MIN((size_t) lengthOrCount, body.length), &stream))
                return nil;
            if (compression == CompressionNone)
                [pixels appendBytes: stream.bytes length: stream.length];
            else if (!appendLZFSE(pixels, stream, bound))
                return nil;
        }
    } else if (compression == CompressionDeepmap2 && le32(rendition.bytes + 24) != PixelFormatRGB5) {
        pixels = decodeDeepmap(body, lengthOrCount, pixelSize, width, height);
    }
    if (pixels == nil || [pixels length] % height != 0 || [pixels length] / height < (size_t) width * pixelSize)
        return nil;
    *strideOut = [pixels length] / height;
    return pixels;
}

// An NSBitmapImageRep of the given region of the pixels, converted to RGBA.
static NSBitmapImageRep *bitmapFromPixels(NSData *pixels, size_t stride, uint32_t pixelFormat, uint32_t x, uint32_t y,
                                          uint32_t width, uint32_t height, CGFloat scale) {
    size_t pixelSize = bytesPerPixel(pixelFormat);
    if (pixelSize == 0 || width == 0 || height == 0 || x + (size_t) width > stride / pixelSize ||
        (size_t) (y + height) * stride > [pixels length])
        return nil;
    NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                     pixelsWide: width
                                                                     pixelsHigh: height
                                                                  bitsPerSample: 8
                                                                samplesPerPixel: 4
                                                                       hasAlpha: YES
                                                                       isPlanar: NO
                                                                 colorSpaceName: NSDeviceRGBColorSpace
                                                                    bytesPerRow: width * 4
                                                                   bitsPerPixel: 32] autorelease];
    uint8_t *out = [rep bitmapData];
    const uint8_t *in = [pixels bytes];
    for (uint32_t row = 0; row < height; row++) {
        const uint8_t *source = in + (size_t) (y + row) * stride + (size_t) x * pixelSize;
        uint8_t *target = out + (size_t) row * width * 4;
        for (uint32_t column = 0; column < width; column++, source += pixelSize, target += 4) {
            if (pixelFormat == PixelFormatARGB) {
                target[0] = source[2];
                target[1] = source[1];
                target[2] = source[0];
                target[3] = source[3];
            } else if (pixelFormat == PixelFormatRGB5) {
                uint16_t color = le16(source);
                target[0] = ((color >> 10) & 31) * 255 / 31;
                target[1] = ((color >> 5) & 31) * 255 / 31;
                target[2] = (color & 31) * 255 / 31;
                target[3] = 255;
            } else {
                target[0] = target[1] = target[2] = source[0];
                target[3] = source[1];
            }
        }
    }
    [rep setSize: NSMakeSize(width / scale, height / scale)];
    return rep;
}

// The stretchable parts of a sliced image. The rendition's layout (that of the link record, for a packed image)
// says how it is cut: 20 and 21 in three across, 23 and 24 in three down, 30 and 31 in nine; the first of each
// pair tiles the middle and the second stretches it. A TLV 1001 holds the number of pieces and their rectangles
// (x, y, width, height), top row first. actool keeps only as much of the middle as the set asks for, so the
// image is that much smaller than its source. Established on macOS 26.7.3 (test tests/appkit-asset-catalog-slices.m).
static void setSlicing(NSImage *image, Span rendition, CGFloat scale) {
    uint16_t layout = le16(rendition.bytes + 36);
    Span link, slices;
    if (layout == RenditionLayoutInternalLink) {
        if (!renditionTLV(rendition, TLVInternalLink, &link) || link.length < 26)
            return;
        layout = le16(link.bytes + 24);
    }
    BOOL across = layout == 20 || layout == 21, down = layout == 23 || layout == 24, nine = layout == 30 || layout == 31;
    if (!across && !down && !nine)
        return;
    size_t count = nine ? 9 : 3;
    if (!renditionTLV(rendition, TLVSlices, &slices) || slices.length < 4 + 16 * count || le32(slices.bytes) != count)
        return;
    const uint8_t *first = slices.bytes + 4;
    CGFloat width = le32(first + 8) / scale, height = le32(first + 12) / scale;
    NSEdgeInsets insets = NSEdgeInsetsMake(0, 0, 0, 0);
    if (across || nine) {
        insets.left = width;
        insets.right = le32(first + 2 * 16 + 8) / scale;
    }
    if (down || nine) {
        insets.top = height;
        insets.bottom = le32(first + (nine ? 6 : 2) * 16 + 12) / scale;
    }
    [image setCapInsets: insets];
    [image setResizingMode: layout == 20 || layout == 23 || layout == 30 ? NSImageResizingModeTile
                                                                         : NSImageResizingModeStretch];
}

// What the leaves of the trees fill in while the catalog's images are indexed.
struct ImageIndex {
    NSMutableDictionary *identifiers;
    NSMutableDictionary *renditions;
    const KeyFormat *format;
};

static void imageFacetLeaf(Span key, Span value, void *context) {
    struct ImageIndex *p = context;
    if (value.length < 6)
        return;
    size_t count = le16(value.bytes + 4);
    if (count > (value.length - 6) / 4)
        return;
    for (size_t i = 0; i < count; i++) {
        const uint8_t *pair = value.bytes + 6 + 4 * i;
        if (le16(pair) != AttributeIdentifier)
            continue;
        NSString *name = [[[NSString alloc] initWithBytes: key.bytes length: key.length encoding: NSUTF8StringEncoding] autorelease];
        if (name != nil)
            [p->identifiers setObject: [NSNumber numberWithUnsignedShort: le16(pair + 2)] forKey: name];
    }
}

static void imageRenditionLeaf(Span key, Span value, void *context) {
    struct ImageIndex *p = context;
    if (value.length < RenditionHeaderSize || memcmp(value.bytes, "ISTC", 4) != 0)
        return;
    NSAssetCatalogRendition *rendition = [[[NSAssetCatalogRendition alloc] init] autorelease];
    rendition->key = key;
    rendition->value = value;
    NSNumber *identifier = [NSNumber numberWithUnsignedShort: keyAttribute(p->format, key, AttributeIdentifier)];
    uint16_t layout = le16(value.bytes + 36);
    if (layout == RenditionLayoutPackedImage)
        identifier = [NSNumber numberWithInt: -1];
    NSMutableArray *list = [p->renditions objectForKey: identifier];
    if (list == nil) {
        list = [NSMutableArray array];
        [p->renditions setObject: list forKey: identifier];
    }
    [list addObject: rendition];
}

@implementation NSAssetCatalog

- (void) _indexImages {
    if (_renditions != nil)
        return;
    NSMutableDictionary *identifiers = [NSMutableDictionary dictionary];
    NSMutableDictionary *renditions = [NSMutableDictionary dictionary];
    BOMStore bom;
    KeyFormat format;
    if (_data != nil && bomOpen((Span) { [_data bytes], [_data length] }, &bom) && readKeyFormat(&bom, &format)) {
        struct ImageIndex index = {identifiers, renditions, &format};
        bomTree(&bom, "FACETKEYS", imageFacetLeaf, &index);
        bomTree(&bom, "RENDITIONS", imageRenditionLeaf, &index);
    }
    _identifiers = [identifiers copy];
    _renditions = [renditions copy];
    _packedImages = [[NSMutableDictionary alloc] init];
}

- (BOOL) _keyFormat: (KeyFormat *) format {
    BOMStore bom;
    return _data != nil && bomOpen((Span) { [_data bytes], [_data length] }, &bom) && readKeyFormat(&bom, format);
}

// The bitmap of an internal link: the frame of the packed rendition whose key
// has the attribute values the link lists.
- (NSBitmapImageRep *) _linkedBitmap: (Span) rendition format: (const KeyFormat *) format scale: (CGFloat) scale {
    Span link;
    if (!renditionTLV(rendition, TLVInternalLink, &link) || link.length < 30 || memcmp(link.bytes, "KLNI", 4) != 0)
        return nil;
    uint32_t x = le32(link.bytes + 8), y = le32(link.bytes + 12), width = le32(link.bytes + 16), height = le32(link.bytes + 20);
    uint32_t keyLength = le32(link.bytes + 26);
    Span pairs;
    if (!spanWithin(link, 30, keyLength, &pairs))
        return nil;

    uint32_t expectedFormat = le32(rendition.bytes + 24);
    NSAssetCatalogRendition *packed = nil;
    for (NSAssetCatalogRendition *candidate in [_renditions objectForKey: [NSNumber numberWithInt: -1]]) {
        if (le32(candidate->value.bytes + 24) != expectedFormat)
            continue;
        BOOL matches = YES;
        size_t pairCount = 0;
        for (size_t i = 0; i + 4 <= pairs.length && matches; i += 4) {
            uint16_t attribute = le16(pairs.bytes + i), value = le16(pairs.bytes + i + 2);
            if (attribute != 0) {
                pairCount++;
                if (keyAttribute(format, candidate->key, attribute) != value)
                    matches = NO;
            }
        }
        if (!matches)
            continue;
        size_t nonZero = 0;
        for (size_t i = 0; i + 2 <= candidate->key.length; i += 2)
            if (le16(candidate->key.bytes + i) != 0)
                nonZero++;
        if (nonZero == pairCount) {
            packed = candidate;
            break;
        }
        if (packed == nil)
            packed = candidate;
    }
    if (packed == nil)
        return nil;

    NSValue *cacheKey = [NSValue valueWithPointer: packed->value.bytes];
    NSArray *decoded = [_packedImages objectForKey: cacheKey];
    if (decoded == nil) {
        size_t stride = 0;
        NSData *pixels = decodeBitmapPixels(packed->value, &stride);
        if (pixels == nil)
            return nil;
        decoded = [NSArray arrayWithObjects: pixels, [NSNumber numberWithUnsignedLong: stride], nil];
        [_packedImages setObject: decoded forKey: cacheKey];
    }
    uint32_t packedHeight = le32(packed->value.bytes + 16);
    if (y > packedHeight || height > packedHeight - y)
        return nil;
    uint32_t topY = packedHeight - y - height;
    return bitmapFromPixels([decoded objectAtIndex: 0], [[decoded objectAtIndex: 1] unsignedLongValue],
                            le32(packed->value.bytes + 24), x, topY, width, height, scale);
}

- (NSImageRep *) _representation: (NSAssetCatalogRendition *) rendition format: (const KeyFormat *) format {
    Span value = rendition->value;
    uint16_t layout = le16(value.bytes + 36);
    uint32_t pixelFormat = le32(value.bytes + 24);
    CGFloat scale = le32(value.bytes + 20) / 100.0;
    if (scale <= 0)
        scale = 1;

    if (pixelFormat == PixelFormatPDF || pixelFormat == PixelFormatSVG || pixelFormat == PixelFormatJPEG) {
        Span data;
        if (!renditionData(value, &data) || data.length < 12 || memcmp(data.bytes, "DWAR", 4) != 0)
            return nil;
        Span payload;
        if (!spanWithin(data, 12, le32(data.bytes + 8), &payload))
            return nil;
        if (pixelFormat == PixelFormatPDF)
            return [NSPDFImageRep imageRepWithData: [NSData dataWithBytes: payload.bytes length: payload.length]];
        if (pixelFormat == PixelFormatJPEG) {
            // The payload is the JPEG file as it was given to actool, with the same wrapper as a PDF.
            NSBitmapImageRep *jpeg = [NSBitmapImageRep imageRepWithData: [NSData dataWithBytes: payload.bytes
                                                                                         length: payload.length]];
            if (jpeg != nil && scale > 1)
                [jpeg setSize: NSMakeSize([jpeg pixelsWide] / scale, [jpeg pixelsHigh] / scale)];
            return jpeg;
        }

        NSData *svgData = svgDocument(payload);
        NSSize pointSize = NSMakeSize(le32(value.bytes + 12) / scale, le32(value.bytes + 16) / scale);
        return NSRenderSVGData(svgData, pointSize, scale);
    }
    if (layout == RenditionLayoutInternalLink)
        return [self _linkedBitmap: value format: format scale: scale];
    size_t stride = 0;
    NSData *pixels = decodeBitmapPixels(value, &stride);
    if (pixels == nil)
        return nil;
    return bitmapFromPixels(pixels, stride, pixelFormat, 0, 0, le32(value.bytes + 12), le32(value.bytes + 16), scale);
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
//  - The weight is the glyph weight nearest to the requested one (compared as doubles, an exact tie going to the
//    heavier); the scale picks
//    the glyph size, small, medium or large, and a symbol without that size uses the nearest one it has.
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

- (NSImage *) symbolImageNamed: (NSString *) name pointSize: (CGFloat) pointSize weight: (CGFloat) weight
                         scale: (NSInteger) symbolScale {
    static const double weights[9] = { -0.8, -0.6, -0.4, 0, 0.23, 0.3, 0.4, 0.56, 0.62 };
    KeyFormat format;
    if (name == nil || ![self _keyFormat: &format] || format.slots[AttributeGlyphWeight] < 0 ||
        format.slots[AttributeGlyphSize] < 0)
        return nil;

    NSAssetCatalogRendition *glyphs[10][4] = { { nil } };
    unsigned ranks[10][4];
    @synchronized(self) {
        [self _indexImages];
        NSNumber *identifier = [_identifiers objectForKey: name];
        for (NSAssetCatalogRendition *rendition in identifier ? [_renditions objectForKey: identifier] : nil) {
            unsigned glyphWeight = keyAttribute(&format, rendition->key, AttributeGlyphWeight);
            unsigned glyphSize = keyAttribute(&format, rendition->key, AttributeGlyphSize);
            if (le32(rendition->value.bytes + 24) != PixelFormatSVG || glyphWeight < 1 || glyphWeight > 9 ||
                glyphSize < 1 || glyphSize > 3)
                continue;
            unsigned rank = keyAttribute(&format, rendition->key, AttributeAppearance) * 2 +
                            (keyAttribute(&format, rendition->key, AttributeDisplayGamut) != 0);
            if (glyphs[glyphWeight][glyphSize] == nil || rank < ranks[glyphWeight][glyphSize]) {
                glyphs[glyphWeight][glyphSize] = rendition;
                ranks[glyphWeight][glyphSize] = rank;
            }
        }
    }

    int chosenWeight = 0;
    volatile double nearest = 0;
    for (int w = 1; w <= 9; w++) {
        if (glyphs[w][1] == nil && glyphs[w][2] == nil && glyphs[w][3] == nil)
            continue;
        // Stored to a double so that the comparison does not depend on the extended precision of the i386 FPU.
        volatile double distance = fabs(weights[w - 1] - (isfinite(weight) ? (double) weight : 0));
        if (chosenWeight == 0 || distance <= nearest) {
            chosenWeight = w;
            nearest = distance;
        }
    }
    if (chosenWeight == 0)
        return nil;
    int wanted = symbolScale >= 1 && symbolScale <= 3 ? (int) symbolScale : 2;
    int chosenSize = 0;
    for (int distance = 0; distance <= 2 && chosenSize == 0; distance++) {
        if (wanted - distance >= 1 && glyphs[chosenWeight][wanted - distance] != nil)
            chosenSize = wanted - distance;
        else if (wanted + distance <= 3 && glyphs[chosenWeight][wanted + distance] != nil)
            chosenSize = wanted + distance;
    }

    Span data, payload;
    Span value = glyphs[chosenWeight][chosenSize]->value;
    NSSize nominal;
    if (!renditionData(value, &data) || data.length < 12 || memcmp(data.bytes, "DWAR", 4) != 0 ||
        !spanWithin(data, 12, le32(data.bytes + 8), &payload))
        return nil;
    NSData *svg = svgDocument(payload);
    if (svg == nil || !svgViewBoxSize(svg, &nominal))
        return nil;

    CGFloat points = isfinite(pointSize) && pointSize > 0 ? pointSize : 13;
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

- (NSDictionary *) _appearanceClasses {
    BOMStore bom;
    if (_data == nil || !bomOpen((Span) { [_data bytes], [_data length] }, &bom))
        return [NSDictionary dictionary];
    return appearanceClasses(&bom);
}

// Of the renditions, one for each variant (the key without the appearance and the display gamut, and the pixel
// format), with the standard gamut if there is one; ordered by scale.
- (NSArray *) _variantsOf: (NSArray *) renditions format: (const KeyFormat *) format {
    NSMutableDictionary *chosen = [NSMutableDictionary dictionary];
    for (NSAssetCatalogRendition *rendition in renditions) {
        uint32_t pixelFormat = le32(rendition->value.bytes + 24);
        NSMutableData *variant = [NSMutableData dataWithBytes: rendition->key.bytes length: rendition->key.length];
        uint16_t zero = 0;
        for (unsigned attribute = 0; attribute < 32; attribute++) {
            long slot = format->slots[attribute];
            if ((attribute == AttributeAppearance || attribute == AttributeDisplayGamut) && slot >= 0 &&
                (size_t) slot < [variant length] / 2)
                [variant replaceBytesInRange: NSMakeRange(2 * slot, 2) withBytes: &zero];
        }
        [variant appendBytes: &pixelFormat length: sizeof(pixelFormat)];
        NSAssetCatalogRendition *previous = [chosen objectForKey: variant];
        if (previous == nil || keyAttribute(format, rendition->key, AttributeDisplayGamut) <
                                       keyAttribute(format, previous->key, AttributeDisplayGamut))
            [chosen setObject: rendition forKey: variant];
    }
    NSMutableArray *ordered = [NSMutableArray arrayWithArray: [chosen allValues]];
    [ordered sortUsingFunction: compareRenditionSizes context: NULL];
    return ordered;
}

- (NSImage *) imageNamed: (NSString *) name {
    KeyFormat format;
    if (name == nil || ![self _keyFormat: &format])
        return nil;
    NSImage *symbol = [self symbolImageNamed: name pointSize: 0 weight: 0 scale: 0];
    if (symbol != nil)
        return symbol;
    @synchronized(self) {
        [self _indexImages];
        NSNumber *identifier = [_identifiers objectForKey: name];
        NSArray *renditions = identifier ? [_renditions objectForKey: identifier] : nil;

        // The renditions for the light appearances and for the dark ones: each takes the ones made for it, and
        // the ones for any appearance when there are none. macOS chooses the appearance before the scale.
        NSDictionary *classes = [self _appearanceClasses];
        NSMutableArray *ofClass[AppearanceHighContrast + 1];
        for (int i = 0; i <= AppearanceHighContrast; i++)
            ofClass[i] = [NSMutableArray array];
        for (NSAssetCatalogRendition *rendition in renditions) {
            uint32_t pixelFormat = le32(rendition->value.bytes + 24);
            uint16_t layout = le16(rendition->value.bytes + 36);
            if (layout == RenditionLayoutColor ||
                (bytesPerPixel(pixelFormat) == 0 && pixelFormat != PixelFormatPDF && pixelFormat != PixelFormatSVG &&
                 pixelFormat != PixelFormatJPEG))
                continue;
            [ofClass[appearanceClass(classes, keyAttribute(&format, rendition->key, AttributeAppearance))]
                    addObject: rendition];
        }
        NSArray *light = [ofClass[AppearanceLight] count] ? ofClass[AppearanceLight] : ofClass[AppearanceAny];
        NSArray *dark = [ofClass[AppearanceDark] count] ? ofClass[AppearanceDark] : ofClass[AppearanceAny];
        if ([light count] == 0)
            light = [dark count] ? dark : ofClass[AppearanceHighContrast];
        if ([dark count] == 0)
            dark = light;

        NSImage *image = nil;
        BOOL template = NO;
        for (int appearance = 0; appearance < (dark == light ? 1 : 2); appearance++) {
            for (NSAssetCatalogRendition *rendition in [self _variantsOf: appearance ? dark : light format: &format]) {
                NSImageRep *rep = [self _representation: rendition format: &format];
                if (rep == nil)
                    continue;
                if (dark != light)
                    [rep _setCatalogDarkAppearance: appearance != 0];
                if (image == nil) {
                    image = [[[NSImage alloc] initWithSize: [rep size]] autorelease];
                    CGFloat scale = le32(rendition->value.bytes + 20) / 100.0;
                    setSlicing(image, rendition->value, scale > 0 ? scale : 1);
                }
                [image addRepresentation: rep];
                uint32_t pixelFormat = le32(rendition->value.bytes + 24);
                if ((bytesPerPixel(pixelFormat) != 0 || pixelFormat == PixelFormatSVG) &&
                    ((le32(rendition->value.bytes + 8) >> 3) & 3) == 1)
                    template = YES;
            }
        }
        [image setTemplate: template];
        return image;
    }
}

- (NSData *) dataNamed: (NSString *) name typeIdentifier: (NSString **) outTypeIdentifier {
    if (name == nil || [name length] == 0)
        return nil;

    KeyFormat format;
    if (![self _keyFormat: &format])
        return nil;

    @synchronized(self) {
        [self _indexImages];
        NSNumber *identifier = [_identifiers objectForKey: name];
        NSArray *renditions = identifier ? [_renditions objectForKey: identifier] : nil;

        NSAssetCatalogRendition *best = nil;
        unsigned bestRank = UINT_MAX;
        Span bestPayload = { NULL, 0 };

        for (NSAssetCatalogRendition *rendition in renditions) {
            uint32_t pixelFormat = le32(rendition->value.bytes + 24);
            uint16_t layout = le16(rendition->value.bytes + 36);
            if (pixelFormat != PixelFormatDATA && layout != RenditionLayoutData)
                continue;

            Span data;
            if (!renditionData(rendition->value, &data) || data.length < 12 || memcmp(data.bytes, "DWAR", 4) != 0)
                continue;
            if (le32(data.bytes + 4) != 0)
                continue;
            Span payload;
            if (!spanWithin(data, 12, le32(data.bytes + 8), &payload))
                continue;

            unsigned rank = keyAttribute(&format, rendition->key, AttributeAppearance) * 2 +
                            (keyAttribute(&format, rendition->key, AttributeDisplayGamut) != 0);
            if (best == nil || rank < bestRank) {
                best = rendition;
                bestRank = rank;
                bestPayload = payload;
            }
        }

        if (best == nil)
            return nil;

        if (outTypeIdentifier != NULL) {
            NSString *typeIdentifier = nil;
            Span utiSpan;
            // The entry of a catalog compiled by actool: the length of the string (with its NUL) as a little-endian word, a
            // reserved word, then the string.
            if (renditionTLV(best->value, TLVUTI, &utiSpan) && utiSpan.length > 8) {
                size_t declared = le32(utiSpan.bytes), available = utiSpan.length - 8;
                size_t len = strnlen((const char *) utiSpan.bytes + 8, declared < available ? declared : available);
                if (len > 0)
                    typeIdentifier = [[[NSString alloc] initWithBytes: utiSpan.bytes + 8
                                                               length: len
                                                             encoding: NSUTF8StringEncoding] autorelease];
            }
            *outTypeIdentifier = [typeIdentifier length] > 0 ? typeIdentifier : @"public.data";
        }
        return [NSData dataWithBytes: bestPayload.bytes length: bestPayload.length];
    }
}

- initWithData: (NSData *) data {
    _colors = [parseCatalogColors(data) retain];
    _data = [data retain];
    return self;
}

- (void) dealloc {
    [_colors release];
    [_data release];
    [_identifiers release];
    [_renditions release];
    [_packedImages release];
    [super dealloc];
}

+ (NSAssetCatalog *) catalogForBundle: (NSBundle *) bundle {
    static NSMutableDictionary *catalogs = nil;
    NSString *path = [(bundle ? bundle : [NSBundle mainBundle]) pathForResource: @"Assets" ofType: @"car"];
    if (path == nil)
        return nil;

    @synchronized([NSAssetCatalog class]) {
        if (catalogs == nil)
            catalogs = [[NSMutableDictionary alloc] init];
        NSAssetCatalog *catalog = [catalogs objectForKey: path];
        if (catalog == nil) {
            NSData *data = [NSData dataWithContentsOfFile: path options: NSDataReadingMappedIfSafe error: NULL];
            catalog = [[[self alloc] initWithData: data ? data : [NSData data]] autorelease];
            [catalogs setObject: catalog forKey: path];
        }
        return catalog;
    }
}

- (NSArray *) colorsNamed: (NSString *) name {
    return name == nil ? nil : [_colors objectForKey: name];
}

@end
