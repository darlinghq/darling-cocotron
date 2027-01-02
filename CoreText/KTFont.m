/* Copyright (c) 2006-2008 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import "KTShaper.h"
#import <CoreText/KTFont.h>
#import <Foundation/NSArray.h>
#import <Onyx2D/O2Exceptions.h>
#import <Onyx2D/O2Font.h>

// The tracking of the system font in hundredths of a point by point size, as the Human Interface Guidelines list it for
// macOS: https://developer.apple.com/design/human-interface-guidelines/typography#macOS-tracking-values
// Sizes between two listed ones are interpolated, and below the first the tracking scales with the size, both as
// black-box observation of CTFontGetAdvancesForGlyphs on macOS 27.3 shows. Test: tests/coretext-system-font-tracking.m
static CGFloat systemTracking(CGFloat size) {
    static const struct {
        short size, tracking;
    } table[] = {
        {6, 24}, {7, 23}, {8, 21}, {9, 17}, {10, 12}, {11, 6}, {12, 0}, {13, -8},
        {14, -15}, {15, -23}, {16, -31}, {17, -43}, {18, -44}, {19, -45}, {20, -45}, {21, -36},
        {22, -26}, {23, -10}, {24, 7}, {25, 15}, {26, 22}, {27, 29}, {28, 38}, {29, 40},
        {30, 40}, {31, 39}, {32, 41}, {33, 40}, {34, 40}, {35, 38}, {36, 37}, {37, 36},
        {38, 37}, {39, 38}, {40, 37}, {41, 36}, {42, 37}, {43, 38}, {44, 37}, {45, 35},
        {46, 36}, {47, 37}, {48, 35}, {49, 33}, {50, 34}, {51, 35}, {52, 33}, {53, 31},
        {54, 32}, {56, 30}, {58, 28}, {60, 26}, {62, 24}, {64, 22}, {66, 19}, {68, 17},
        {70, 14}, {72, 14}, {76, 7}, {80, 0},
    };
    const int count = sizeof(table) / sizeof(table[0]);
    if (size <= table[0].size)
        return table[0].tracking / 100.0 * size / table[0].size;
    for (int i = 1; i < count; i++)
        if (size <= table[i].size)
            return (table[i - 1].tracking + (size - table[i - 1].size) * (table[i].tracking - table[i - 1].tracking) /
                                                    (table[i].size - table[i - 1].size)) /
                    100.0;
    return 0;
}

@implementation KTFont

- initWithFont: (CGFontRef) font size: (CGFloat) size {
    _font = CGFontRetain(font);
    _unitsPerEm = CGFontGetUnitsPerEm(_font);
    _size = size;
    return self;
}

- initWithUIFontType: (CTFontUIFontType) uiFontType
                size: (CGFloat) size
            language: (NSString *) language
{
    O2InvalidAbstractInvocation();
    return nil;
}

- (void) dealloc {
    KTShapingReleaseFont(_shaper);
    CGFontRelease(_font);
    [super dealloc];
}

- (CFTypeID) _cfTypeID {
    return CTFontGetTypeID();
}

- (CFStringRef) copyName {
    return CGFontCopyFullName(_font);
}

- (CGFontRef) copyGraphicsFont {
    return CGFontRetain(_font);
}

// A CTFont can be used where an NSFont is expected (the two are toll-free
// bridged), so answer NSFont's identity methods too.
- (NSString *) fontName {
    return [(NSString *) CTFontCopyPostScriptName((CTFontRef) self) autorelease];
}

- (NSString *) familyName {
    return [(NSString *) CTFontCopyFamilyName((CTFontRef) self) autorelease];
}

- (id) printerFont {
    return self;
}

- (id) screenFont {
    return self;
}

- (CGFloat) pointSize {
    return _size;
}

- (CGFloat) fontSize {
    return _size;
}

- (CGRect) boundingRect {
    if (_unitsPerEm == 0)
        return CGRectZero;
    CGRect box = CGFontGetFontBBox(_font);
    CGFloat scale = _size / _unitsPerEm;
    return CGRectMake(box.origin.x * scale, box.origin.y * scale,
                      box.size.width * scale, box.size.height * scale);
}

// The system font's ratios are applied to the size directly: whole units of the face's em would round them.
- (CGFloat) ascender {
    if (O2FontUsesSystemLineMetrics((O2FontRef) _font))
        return _size * O2FontSystemAscent / O2FontSystemEm;

    CGFloat ascent = CGFontGetAscent(_font);

    return (ascent / _unitsPerEm) * _size;
}

// CT descenter is the opposite of the CG one on Cocoa
- (CGFloat) descender {
    if (O2FontUsesSystemLineMetrics((O2FontRef) _font))
        return _size * O2FontSystemDescent / O2FontSystemEm;

    CGFloat descent = CGFontGetDescent(_font);
    return -(descent / _unitsPerEm) * _size;
}

- (CGFloat) leading {
    CGFloat leading = CGFontGetLeading(_font);

    return (leading / _unitsPerEm) * _size;
}

- (CGFloat) underlineThickness {
    O2InvalidAbstractInvocation();
    return 0;
}

- (CGFloat) underlinePosition {
    O2InvalidAbstractInvocation();
    return 0;
}

- (CGFloat) italicAngle {
    return CGFontGetItalicAngle(_font);
}

- (CGFloat) xHeight {
    CGFloat xHeight = CGFontGetXHeight(_font);

    return (xHeight / _unitsPerEm) * _size;
}

- (CGFloat) capHeight {
    CGFloat capHeight = CGFontGetCapHeight(_font);

    return (capHeight / _unitsPerEm) * _size;
}

- (NSUInteger) numberOfGlyphs {
    return CGFontGetNumberOfGlyphs(_font);
}

- (CGPoint) positionOfGlyph: (CGGlyph) current
            precededByGlyph: (CGGlyph) previous
                  isNominal: (BOOL *) isNominalp
{
    int advancement;

    if (previous == 0)
        return CGPointMake(0, 0);

    *isNominalp = YES;
    CGFontGetGlyphAdvances(_font, &previous, 1, &advancement);

    return CGPointMake(((CGFloat) advancement / _unitsPerEm) * _size, 0);
}

- (CGFloat) kerningBetweenGlyph: (CGGlyph) first andGlyph: (CGGlyph) second {
    return 0;
}

- (void) getGlyphs: (CGGlyph *) glyphs
        forCharacters: (const unichar *) characters
               length: (NSUInteger) length
{
    int i;

    for (i = 0; i < length; i++) {
        uint16_t code = characters[i];
        uint8_t group = code >> 8;
        uint8_t index = code & 0xFF;

        if (_twoLevel[group] == NULL)
            glyphs[i] = 0;
        else
            glyphs[i] = _twoLevel[group][index];
    }
}

- (void) _getHorizontalAdvances: (CGSize *) advancements
                       forGlyphs: (const CGGlyph *) glyphs
                   count: (NSUInteger) count
{
    int advances[count];

    CGFontGetGlyphAdvances(_font, glyphs, count, advances);
    // The system font's advances carry its tracking; the glyph advances of the CGFont do not.
    CGFloat tracking = O2FontIsBundledSystemFont((O2FontRef) _font) ? systemTracking(_size) : 0;
    for (int i = 0; i < count; i++) {
        advancements[i].width =
                ((CGFloat) advances[i] / (CGFloat) _unitsPerEm) * _size + (advances[i] != 0 ? tracking : 0);
        advancements[i].height = 0;
    }
}

- (void) getVerticalAdvancements: (CGSize *) advancements
                       forGlyphs: (const CGGlyph *) glyphs
                           count: (NSUInteger) count
{
    int advances[count];

    O2FontGetGlyphVerticalAdvances((O2FontRef) _font, glyphs, count, advances);
    for (NSUInteger i = 0; i < count; i++) {
        advancements[i].width =
                ((CGFloat) advances[i] / (CGFloat) _unitsPerEm) * _size;
        advancements[i].height = 0;
    }
}

// The rest of NSFont's glyph interface. A CTFontRef is toll-free bridged to
// NSFont, so code holding one can send these messages to it. The glyph
// parameters in the legacy methods are NSGlyph (unsigned int).

- (CGRect) boundingRectForGlyph: (unsigned int) glyph {
    return [self boundingRectForCGGlyph: (CGGlyph) glyph];
}

- (CGRect) boundingRectForCGGlyph: (CGGlyph) glyph {
    CGRect rect = CGRectZero;
    [self getBoundingRects: &rect forCGGlyphs: &glyph count: 1];
    return rect;
}

- (void) getBoundingRects: (CGRect *) rects forCGGlyphs: (const CGGlyph *) glyphs count: (NSUInteger) count {
    if (rects == NULL || glyphs == NULL || count == 0)
        return;
    CTFontRef font = (CTFontRef) self;
    CTFontOrientation orientation = KTFontIsVertical(self)
            ? kCTFontOrientationVertical : kCTFontOrientationHorizontal;
    CTFontGetBoundingRectsForGlyphs(font, orientation, glyphs, rects, count);
}

// NSNativeShortGlyphPacking
- (NSUInteger) glyphPacking {
    return 0;
}

- (NSUInteger) glyphWithName: (NSString *) name {
    return name == nil ? 0 : CTFontGetGlyphWithName((CTFontRef) self, (CFStringRef) name);
}

- (BOOL) glyphIsEncoded: (uint32_t) glyph {
    return glyph < [self numberOfGlyphs];
}

- (CGSize) advancementForGlyph: (uint32_t) glyph {
    return [self advancementForCGGlyph: (CGGlyph) glyph];
}

- (CGSize) advancementForCGGlyph: (CGGlyph) glyph {
    CGSize advance = CGSizeZero;
    [self getAdvancements: &advance forCGGlyphs: &glyph count: 1];
    return advance;
}

- (void) getAdvancements: (CGSize *) advancements forCGGlyphs: (const CGGlyph *) glyphs count: (NSUInteger) count {
    if (advancements == NULL || glyphs == NULL || count == 0)
        return;
    CTFontRef font = (CTFontRef) self;
    CTFontOrientation orientation = KTFontIsVertical(self)
            ? kCTFontOrientationVertical : kCTFontOrientationHorizontal;
    CTFontGetAdvancesForGlyphs(font, orientation, glyphs, advancements, count);
}

- (void) getAdvancements: (CGSize *) advancements forGlyphs: (const unsigned int *) glyphs count: (NSUInteger) count {
    if (advancements == NULL || glyphs == NULL)
        return;
    CGGlyph converted[128];
    while (count != 0) {
        NSUInteger length = MIN(count, sizeof(converted) / sizeof(*converted));
        for (NSUInteger i = 0; i < length; i++)
            converted[i] = (CGGlyph) glyphs[i];
        [self getAdvancements: advancements forCGGlyphs: converted count: length];
        count -= length;
        glyphs += length;
        advancements += length;
    }
}

- (CGSize) maximumAdvancement {
    enum { batchSize = 256 };
    CGGlyph glyphs[batchSize];
    CGSize advances[batchSize];
    CGSize max = CGSizeZero;
    NSUInteger glyphCount = [self numberOfGlyphs];

    for (NSUInteger offset = 0; offset < glyphCount; offset += batchSize) {
        NSUInteger batch = MIN((NSUInteger) batchSize, glyphCount - offset);
        for (NSUInteger i = 0; i < batch; i++)
            glyphs[i] = (CGGlyph) (offset + i);
        [self _getHorizontalAdvances: advances forGlyphs: glyphs count: batch];
        for (NSUInteger i = 0; i < batch; i++) {
            max.width = MAX(max.width, advances[i].width);
            max.height = MAX(max.height, advances[i].height);
        }
    }
    return max;
}

- (CFCharacterSetRef) copyCharacterSet {
    return NULL;
}

- (CGPathRef) createPathForGlyph: (CGGlyph) glyph
                       transform: (CGAffineTransform *) xform
{
    // Glyph outlines are not available; CTFontCreatePathForGlyph reports
    // that as NULL.
    return NULL;
}

@end
