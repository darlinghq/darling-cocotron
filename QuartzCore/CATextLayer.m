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

#import "CARetire.h"
#import <QuartzCore/CATextLayer.h>
#import <CoreText/CTFont.h>
#import "CAKeyedCoding.h"
#import "CALayerInternal.h"
#include "darling-ustring.h"

NSString *const kCAAlignmentNatural = @"natural";
NSString *const kCAAlignmentLeft = @"left";
NSString *const kCAAlignmentRight = @"right";
NSString *const kCAAlignmentCenter = @"center";
NSString *const kCAAlignmentJustified = @"justified";

NSString *const kCATruncationNone = @"none";
NSString *const kCATruncationStart = @"start";
NSString *const kCATruncationEnd = @"end";
NSString *const kCATruncationMiddle = @"middle";

static void replaceColor(CGColorRef *slot, CGColorRef value) {
    if (*slot == value)
        return;
    if (value)
        CGColorRetain(value);
    CAReplaceCFObject((const void **) slot, value);
}

// -fontName of an NSFont, declared here to avoid importing AppKit.
@interface NSObject (CATextLayerFontNames)
- (NSString *) fontName;
@end

// A graphics font for the layer's font property: a CGFont, a CTFont, a font
// name, or a font object with a name (NSFont). Falls back to Helvetica and
// other common families when the name can't be resolved.
static CGFontRef createGraphicsFont(CFTypeRef font) {
    NSString *name = nil;
    id object = (id) font;

    // CGFontRef and CTFontRef are the O2Font and KTFont classes here, so the
    // type of a CF object can't be told from its CF type ID.
    if ([object isKindOfClass: NSClassFromString(@"O2Font")])
        return CGFontRetain((CGFontRef) font);

    if ([object isKindOfClass: NSClassFromString(@"KTFont")]) {
        CGFontRef graphicsFont = CTFontCopyGraphicsFont((CTFontRef) font, NULL);
        if (graphicsFont != NULL)
            return graphicsFont;
    } else if ([object isKindOfClass: [NSString class]]) {
        name = object;
    } else if ([object respondsToSelector: @selector(fontName)]) {
        name = [object fontName];
    }

    NSMutableArray *candidates = [NSMutableArray array];
    if (name != nil)
        [candidates addObject: name];
    [candidates addObjectsFromArray: [NSArray arrayWithObjects: @"Helvetica", @"Arial", @"DejaVu Sans", nil]];

    for (NSString *candidate in candidates) {
        CGFontRef result = CGFontCreateWithFontName((CFStringRef) candidate);
        if (result != NULL)
            return result;
    }
    return NULL;
}

// Glyphs and advances for a line of text; the caller frees both arrays.
static CGFloat layoutLine(CTFontRef font, NSString *line, CGGlyph **outGlyphs,
                          CGSize **outAdvances)
{
    NSUInteger length = [line length];
    UniChar *characters = malloc(MAX(length, 1) * sizeof(UniChar));
    CGGlyph *glyphs = malloc(MAX(length, 1) * sizeof(CGGlyph));
    CGSize *advances = malloc(MAX(length, 1) * sizeof(CGSize));
    CGFloat width = 0;

    if (length > 0) {
        [line getCharacters: characters range: NSMakeRange(0, length)];
        CTFontGetGlyphsForCharacters(font, characters, glyphs, length);
        CTFontGetAdvancesForGlyphs(font, 0, glyphs, advances, length);
        for (NSUInteger i = 0; i < length; i++)
            width += advances[i].width;
    }
    free(characters);

    if (outGlyphs)
        *outGlyphs = glyphs;
    else
        free(glyphs);
    if (outAdvances)
        *outAdvances = advances;
    else
        free(advances);
    return width;
}

// The CoreText truncation type for a truncationMode, or NO for none (and for
// a string that is not one of the documented modes).
static BOOL truncationTypeForMode(NSString *mode, CTLineTruncationType *type) {
    if ([mode isEqualToString: kCATruncationStart])
        *type = kCTLineTruncationStart;
    else if ([mode isEqualToString: kCATruncationEnd])
        *type = kCTLineTruncationEnd;
    else if ([mode isEqualToString: kCATruncationMiddle])
        *type = kCTLineTruncationMiddle;
    else
        return NO;
    return YES;
}

// Draws a line that is wider than the bounds cut down to their width, with an
// ellipsis where the text is missing. CoreText makes the cut; it adds no
// token of its own, so the ellipsis is passed in. NO when CoreText has no
// truncated line to give (the ellipsis alone does not fit): the caller draws
// the line whole then.
static BOOL drawTruncatedLine(CGContextRef context, CTFontRef font,
                              NSString *text, CTLineTruncationType type,
                              NSString *alignmentMode, CGRect bounds,
                              CGFloat baseline)
{
    // the layer lays its other lines out one glyph per character: a cut line must look like them
    NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys: (id) font, (id) kCTFontAttributeName,
            [NSNumber numberWithBool: YES], @"KTDefaultFeaturesDisabled", nil];
    NSAttributedString *string =
            [[NSAttributedString alloc] initWithString: text attributes: attributes];
    NSAttributedString *ellipsis =
            [[NSAttributedString alloc] initWithString: DARLING_USTR("\u2026") attributes: attributes];
    CTLineRef line = CTLineCreateWithAttributedString((CFAttributedStringRef) string);
    CTLineRef token = CTLineCreateWithAttributedString((CFAttributedStringRef) ellipsis);
    CTLineRef truncated = (line != NULL && token != NULL)
            ? CTLineCreateTruncatedLine(line, bounds.size.width, type, token)
            : NULL;

    if (truncated != NULL) {
        double width = CTLineGetTypographicBounds(truncated, NULL, NULL, NULL);
        CGFloat x = CGRectGetMinX(bounds);
        if ([alignmentMode isEqualToString: kCAAlignmentRight])
            x = CGRectGetMaxX(bounds) - width;
        else if ([alignmentMode isEqualToString: kCAAlignmentCenter])
            x = CGRectGetMinX(bounds) + (bounds.size.width - width) / 2;
        CGContextSetTextPosition(context, x, baseline);
        CTLineDraw(truncated, context);
        CFRelease(truncated);
    }
    if (line != NULL)
        CFRelease(line);
    if (token != NULL)
        CFRelease(token);
    [string release];
    [ellipsis release];
    return truncated != NULL;
}

@implementation CATextLayer

- (void) _setTextDefaults {
    NS_EXTRA(CATextLayer, self)->_fontSize = 36;
    NS_EXTRA(CATextLayer, self)->_foregroundColor = CGColorCreateGenericRGB(1, 1, 1, 1);
    NS_EXTRA(CATextLayer, self)->_alignmentMode = [kCAAlignmentNatural copy];
    NS_EXTRA(CATextLayer, self)->_truncationMode = [kCATruncationNone copy];
    NS_EXTRA(CALayer, self)->_needsDisplay = YES;
}

- init {
    self = [super init];
    if (self != nil)
        [self _setTextDefaults];
    return self;
}

// Keys are written only when they differ from the defaults. A font that is
// not a name (NSFont, CTFont, CGFont) is archived as NSNull, so the layer
// comes back without a font.
- (void) _encodeAttributes: (CAArchiveWriter *) w {
    [super _encodeAttributes: w];
    if (NS_EXTRA(CATextLayer, self)->_string != nil)
        [w encodeObject: NS_EXTRA(CATextLayer, self)->_string forKey: @"string"];
    if (NS_EXTRA(CATextLayer, self)->_font != NULL)
        [w encodeObject: [(id) NS_EXTRA(CATextLayer, self)->_font isKindOfClass: [NSString class]] ? (id) NS_EXTRA(CATextLayer, self)->_font : (id) [NSNull null]
                 forKey: @"font"];
    if (NS_EXTRA(CATextLayer, self)->_fontSize != 36)
        [w encodeDouble: NS_EXTRA(CATextLayer, self)->_fontSize forKey: @"fontSize"];
    if (NS_EXTRA(CATextLayer, self)->_foregroundColor != NULL) {
        const CGFloat *c = CGColorGetComponents(NS_EXTRA(CATextLayer, self)->_foregroundColor);
        BOOL white = CGColorGetNumberOfComponents(NS_EXTRA(CATextLayer, self)->_foregroundColor) == 4 && c[0] == 1 && c[1] == 1 &&
                     c[2] == 1 && c[3] == 1;
        if (!white)
            [w encodeColor: NS_EXTRA(CATextLayer, self)->_foregroundColor forKey: @"foregroundColor"];
    }
    if (NS_EXTRA(CATextLayer, self)->_wrapped)
        [w encodeBool: YES forKey: @"wrapped"];
    if (![NS_EXTRA(CATextLayer, self)->_alignmentMode isEqualToString: kCAAlignmentNatural])
        [w encodeObject: NS_EXTRA(CATextLayer, self)->_alignmentMode forKey: @"alignmentMode"];
    if (![NS_EXTRA(CATextLayer, self)->_truncationMode isEqualToString: kCATruncationNone])
        [w encodeObject: NS_EXTRA(CATextLayer, self)->_truncationMode forKey: @"truncationMode"];
    if (NS_EXTRA(CATextLayer, self)->_allowsFontSubpixelQuantization)
        [w encodeBool: YES forKey: @"allowsFontSubpixelQuantization"];
}

- (void) _decodeAttributes: (CAArchiveReader *) r {
    [self _setTextDefaults];
    [super _decodeAttributes: r];
    id string = [r decodeObjectOfClasses: [NSSet setWithObjects: [NSString class], [NSAttributedString class], nil]
                                  forKey: @"string"];
    if (string != nil)
        [self setString: string];
    id font = [r decodeObjectOfClasses: [NSSet setWithObjects: [NSString class], [NSNull class], nil] forKey: @"font"];
    if ([font isKindOfClass: [NSString class]])
        [self setFont: (CFTypeRef) font];
    double real;
    BOOL flag;
    if ([r decodeDouble: &real forKey: @"fontSize"])
        NS_EXTRA(CATextLayer, self)->_fontSize = real;
    CGColorRef color = [r copyColorForKey: @"foregroundColor"];
    if (color != NULL) {
        [self setForegroundColor: color];
        CGColorRelease(color);
    }
    if ([r decodeBool: &flag forKey: @"wrapped"])
        NS_EXTRA(CATextLayer, self)->_wrapped = flag;
    NSString *mode = [r decodeStringForKey: @"alignmentMode"];
    if (mode != nil)
        [self setAlignmentMode: mode];
    mode = [r decodeStringForKey: @"truncationMode"];
    if (mode != nil)
        [self setTruncationMode: mode];
    if ([r decodeBool: &flag forKey: @"allowsFontSubpixelQuantization"])
        NS_EXTRA(CATextLayer, self)->_allowsFontSubpixelQuantization = flag;
}

- initWithLayer: (id) layer {
    self = [super initWithLayer: layer];
    if (self == nil)
        return nil;
    [self _setTextDefaults];
    if ([self _isPresentationCopyOf: layer]) {
        CATextLayer *other = layer;
        [self setString: [other string]];
        [self setFont: [other font]];
        [self setFontSize: [other fontSize]];
        [self setForegroundColor: [other foregroundColor]];
        [self setWrapped: [other isWrapped]];
        [self setAlignmentMode: [other alignmentMode]];
        [self setTruncationMode: [other truncationMode]];
        [self setAllowsFontSubpixelQuantization: [other allowsFontSubpixelQuantization]];
    }
    return self;
}

+ (BOOL) _redrawsForAnimationOfKey: (NSString *) key {
    return [key isEqualToString: @"fontSize"] || [key isEqualToString: @"foregroundColor"] ||
           [super _redrawsForAnimationOfKey: key];
}

- (void) _takeAnimatedValuesOf: (CALayer *) layer atTime: (CFTimeInterval) time {
    CATextLayer *model = (CATextLayer *) layer;

    [self setFontSize: _CALayerAnimatedNumber(model, @"fontSize", [model fontSize], time)];
    [self setForegroundColor: _CALayerAnimatedColor(model, @"foregroundColor", [model foregroundColor], time)];
}

- (void) dealloc {
    [NS_EXTRA(CATextLayer, self)->_string release];
    if (NS_EXTRA(CATextLayer, self)->_font)
        CFRelease(NS_EXTRA(CATextLayer, self)->_font);
    if (NS_EXTRA(CATextLayer, self)->_foregroundColor)
        CGColorRelease(NS_EXTRA(CATextLayer, self)->_foregroundColor);
    [NS_EXTRA(CATextLayer, self)->_alignmentMode release];
    [NS_EXTRA(CATextLayer, self)->_truncationMode release];
    NS_EXTRA_FREE(CATextLayer, self);
    [super dealloc];
}

- (id) string {
    return NS_EXTRA(CATextLayer, self)->_string;
}

- (void) setString: (id) string {
    string = [string copy];
    CAReplaceObject((id *) &NS_EXTRA(CATextLayer, self)->_string, string);
    [self setNeedsDisplay];
}

- (CFTypeRef) font {
    return NS_EXTRA(CATextLayer, self)->_font;
}

- (void) setFont: (CFTypeRef) font {
    if (font)
        CFRetain(font);
    CAReplaceCFObject((const void **) &NS_EXTRA(CATextLayer, self)->_font, font);
    [self setNeedsDisplay];
}

- (CGFloat) fontSize {
    return NS_EXTRA(CATextLayer, self)->_fontSize;
}

- (void) setFontSize: (CGFloat) size {
    NS_EXTRA(CATextLayer, self)->_fontSize = size;
    [self setNeedsDisplay];
}

- (CGColorRef) foregroundColor {
    return NS_EXTRA(CATextLayer, self)->_foregroundColor;
}

- (void) setForegroundColor: (CGColorRef) color {
    replaceColor(&NS_EXTRA(CATextLayer, self)->_foregroundColor, color);
    [self setNeedsDisplay];
}

- (BOOL) isWrapped {
    return NS_EXTRA(CATextLayer, self)->_wrapped;
}

- (void) setWrapped: (BOOL) wrapped {
    NS_EXTRA(CATextLayer, self)->_wrapped = wrapped;
    [self setNeedsDisplay];
}

- (NSString *) alignmentMode {
    return NS_EXTRA(CATextLayer, self)->_alignmentMode;
}

- (void) setAlignmentMode: (NSString *) mode {
    mode = [mode copy];
    CAReplaceObject((id *) &NS_EXTRA(CATextLayer, self)->_alignmentMode, mode);
    [self setNeedsDisplay];
}

- (NSString *) truncationMode {
    return NS_EXTRA(CATextLayer, self)->_truncationMode;
}

- (void) setTruncationMode: (NSString *) mode {
    mode = [mode copy];
    CAReplaceObject((id *) &NS_EXTRA(CATextLayer, self)->_truncationMode, mode);
    [self setNeedsDisplay];
}

- (BOOL) allowsFontSubpixelQuantization {
    return NS_EXTRA(CATextLayer, self)->_allowsFontSubpixelQuantization;
}

- (void) setAllowsFontSubpixelQuantization: (BOOL) value {
    NS_EXTRA(CATextLayer, self)->_allowsFontSubpixelQuantization = value;
}

// Splits the text at line breaks and, when wrapped, at spaces to fit the width.
- (NSArray *) _linesForText: (NSString *) text
                       font: (CTFontRef) font
                      width: (CGFloat) width
{
    // The line extent treats CRLF as one break; splitting at every newline
    // character would add an empty line for each CRLF.
    NSMutableArray *paragraphs = [NSMutableArray array];
    NSUInteger length = [text length];
    for (NSUInteger index = 0; index < length;) {
        NSUInteger start, end, contentsEnd;
        [text getLineStart: &start
                       end: &end
               contentsEnd: &contentsEnd
                  forRange: NSMakeRange(index, 0)];
        [paragraphs addObject:
                [text substringWithRange: NSMakeRange(start, contentsEnd - start)]];
        index = end;
    }
    if (!NS_EXTRA(CATextLayer, self)->_wrapped || width <= 0)
        return paragraphs;

    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *paragraph in paragraphs) {
        NSMutableString *current = [NSMutableString string];
        for (NSString *word in [paragraph componentsSeparatedByString: @" "]) {
            NSString *candidate =
                    [current length] ? [current stringByAppendingFormat: @" %@", word]
                                     : word;
            if ([current length] && layoutLine(font, candidate, NULL, NULL) > width) {
                [lines addObject: [[current copy] autorelease]];
                [current setString: word];
            } else {
                [current setString: candidate];
            }
        }
        [lines addObject: [[current copy] autorelease]];
    }
    return lines;
}

// Lines are laid out from the top of the bounds down, aligned per alignmentMode.
- (void) drawInContext: (CGContextRef) context {
    [super drawInContext: context];

    // Read once: another thread may set these while we draw.
    id string = NS_EXTRA(CATextLayer, self)->_string;
    CFTypeRef layerFont = NS_EXTRA(CATextLayer, self)->_font;
    CGColorRef foregroundColor = NS_EXTRA(CATextLayer, self)->_foregroundColor;
    NSString *alignmentMode = NS_EXTRA(CATextLayer, self)->_alignmentMode;
    NSString *truncationMode = NS_EXTRA(CATextLayer, self)->_truncationMode;

    NSString *text = nil;
    if ([string isKindOfClass: [NSAttributedString class]])
        text = [string string];
    else if ([string isKindOfClass: [NSString class]])
        text = string;
    if ([text length] == 0 || NS_EXTRA(CATextLayer, self)->_fontSize <= 0 || foregroundColor == NULL)
        return;

    CGFontRef graphicsFont = createGraphicsFont(layerFont);
    if (graphicsFont == NULL)
        return;
    CTFontRef font =
            CTFontCreateWithGraphicsFont(graphicsFont, NS_EXTRA(CATextLayer, self)->_fontSize, NULL, NULL);
    if (font == NULL) {
        CGFontRelease(graphicsFont);
        return;
    }

    CGRect bounds = [self bounds];
    CGFloat ascent = CTFontGetAscent(font);
    CGFloat descent = fabs(CTFontGetDescent(font));
    CGFloat lineHeight = ceil(ascent + descent + CTFontGetLeading(font));

    CGContextSaveGState(context);
    CGContextSetFillColorWithColor(context, foregroundColor);
    CGContextSetFont(context, graphicsFont);
    CGContextSetFontSize(context, NS_EXTRA(CATextLayer, self)->_fontSize);
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);

    CGFloat baseline = CGRectGetMaxY(bounds) - ascent;
    for (NSString *line in [self _linesForText: text
                                          font: font
                                         width: bounds.size.width]) {
        if (baseline + ascent < CGRectGetMinY(bounds))
            break;

        CGGlyph *glyphs;
        CGSize *advances;
        CGFloat width = layoutLine(font, line, &glyphs, &advances);

        // A line too wide for an unwrapped layer is cut per truncationMode.
        CTLineTruncationType truncation;
        if (!NS_EXTRA(CATextLayer, self)->_wrapped && width > bounds.size.width &&
            truncationTypeForMode(truncationMode, &truncation) &&
            drawTruncatedLine(context, font, line, truncation,
                              alignmentMode, bounds, baseline)) {
            free(glyphs);
            free(advances);
            baseline -= lineHeight;
            continue;
        }

        CGFloat x = CGRectGetMinX(bounds);
        if ([alignmentMode isEqualToString: kCAAlignmentRight])
            x = CGRectGetMaxX(bounds) - width;
        else if ([alignmentMode isEqualToString: kCAAlignmentCenter])
            x = CGRectGetMinX(bounds) + (bounds.size.width - width) / 2;

        if ([line length] > 0) {
            CGContextSetTextPosition(context, x, baseline);
            CGContextShowGlyphsWithAdvances(context, glyphs, advances,
                                            [line length]);
        }
        free(glyphs);
        free(advances);
        baseline -= lineHeight;
    }

    CGContextRestoreGState(context);
    CFRelease(font);
    CGFontRelease(graphicsFont);
}

@end
