/*
 * Copyright (C) 2026 Darling Developers
 */
#import <Foundation/NSData.h>
#import <Foundation/NSGeometry.h>

@class NSBitmapImageRep;

// Rasterizes a subset of SVG 1.1/2 vector graphics (paths, basic shapes, groups,
// transforms, fills, strokes) into an RGBA NSBitmapImageRep. Internal helper of the asset catalog and
// symbol glyph code: not exported from AppKit.
__attribute__((visibility("hidden")))
NSBitmapImageRep *NSRenderSVGData(NSData *svgData, NSSize pointSize, CGFloat scale);

// Renders an asset-catalog vector glyph SVG: contours are filled even when the SVG specifies
// fill="none" with a stroke, and strokes are not drawn (matching macOS 26.1 custom symbol rendering).
__attribute__((visibility("hidden")))
NSBitmapImageRep *NSRenderSVGSymbolData(NSData *svgData, NSSize pointSize, CGFloat scale);
