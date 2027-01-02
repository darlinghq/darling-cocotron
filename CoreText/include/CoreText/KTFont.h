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
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CTFont.h>
#import <Foundation/NSString.h>

enum { CGNullGlyph = 0x0 };

@interface KTFont : NSObject {
    CGFontRef _font;
    CGFloat _size;
    CGFloat _unitsPerEm;
    CGGlyph **_twoLevel;
    @public const void *_shaping; // see KTFontShapingSlot()
    void *_shaper;                // see KTFontShaperSlot()
}

- initWithFont: (CGFontRef) font size: (CGFloat) size;
- initWithUIFontType: (CTFontUIFontType) uiFontType
                size: (CGFloat) size
            language: (NSString *) language;

- (CFStringRef) copyName;
- (CGFontRef) copyGraphicsFont;
- (CGFloat) pointSize;
- (CGFloat) fontSize;

- (CGRect) boundingRect;
- (CGSize) maximumAdvancement;
- (CGFloat) ascender;
- (CGFloat) descender;
- (CGFloat) leading;
- (CGFloat) underlineThickness;
- (CGFloat) underlinePosition;
- (CGFloat) italicAngle;
- (CGFloat) leading;
- (CGFloat) xHeight;
- (CGFloat) capHeight;

- (NSUInteger) numberOfGlyphs;

- (CGPoint) positionOfGlyph: (CGGlyph) current
            precededByGlyph: (CGGlyph) previous
                  isNominal: (BOOL *) isNominalp;

// The pair kerning adjustment in points between two glyphs, to be added to the
// advance of the first. Zero for a font without kerning data.
- (CGFloat) kerningBetweenGlyph: (CGGlyph) first andGlyph: (CGGlyph) second;

- (void) getGlyphs: (CGGlyph *) glyphs
        forCharacters: (const unichar *) characters
               length: (NSUInteger) length;

// -getAdvancements:forGlyphs:count: is NSFont's, with its wider glyphs.
- (void) _getHorizontalAdvances: (CGSize *) advancements
                       forGlyphs: (const CGGlyph *) glyphs
                   count: (NSUInteger) count;

- (void) getVerticalAdvancements: (CGSize *) advancements
                       forGlyphs: (const CGGlyph *) glyphs
                           count: (NSUInteger) count;

// The Unicode characters the font has glyphs for, or NULL when unknown.
// The caller owns the returned set.
- (CFCharacterSetRef) copyCharacterSet;
- (CGPathRef) createPathForGlyph: (CGGlyph) glyph
                       transform: (CGAffineTransform *) xform;

@end

// Whether the font was made with the vertical trait. Cheap, unlike CTFontGetSymbolicTraits(), which reads font tables.
extern BOOL KTFontIsVertical(KTFont *font);
