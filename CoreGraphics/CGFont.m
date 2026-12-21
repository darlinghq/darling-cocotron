/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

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

#import <CoreGraphics/CGFont.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Font_freetype.h>

// CGFontRef is an O2Font; give it CGFont's type ID for CFGetTypeID.
@implementation O2Font (CGFontTypeID)

- (CFTypeID) _cfTypeID {
    return CGFontGetTypeID();
}

@end

CFTypeID CGFontGetTypeID(void) {
    return (CFTypeID) [O2Font self];
}

CGFontRef CGFontCreateWithFontName(CFStringRef name) {
    return (CGFontRef)O2FontCreateWithFontName((NSString *) name);
}

CGFontRef CGFontRetain(CGFontRef self) {
    return (CGFontRef)O2FontRetain((O2FontRef)self);
}

void CGFontRelease(CGFontRef self) {
    O2FontRelease((O2FontRef)self);
}

CFStringRef CGFontCopyFullName(CGFontRef self) {
    return (CFStringRef) O2FontCopyFullName((O2FontRef)self);
}

CFStringRef CGFontCopyPostScriptName(CGFontRef self) {
    if (self == NULL)
        return NULL;
    return O2FontCopyPostScriptName((O2FontRef) self);
}

int CGFontGetUnitsPerEm(CGFontRef self) {
    return O2FontGetUnitsPerEm((O2FontRef)self);
}

int CGFontGetAscent(CGFontRef self) {
    return O2FontGetAscent((O2FontRef)self);
}

int CGFontGetDescent(CGFontRef self) {
    return O2FontGetDescent((O2FontRef)self);
}

int CGFontGetLeading(CGFontRef self) {
    return O2FontGetLeading((O2FontRef)self);
}

int CGFontGetCapHeight(CGFontRef self) {
    return O2FontGetCapHeight((O2FontRef)self);
}

int CGFontGetXHeight(CGFontRef self) {
    return O2FontGetXHeight((O2FontRef)self);
}

CGFloat CGFontGetItalicAngle(CGFontRef self) {
    return O2FontGetItalicAngle((O2FontRef)self);
}

CGFloat CGFontGetStemV(CGFontRef self) {
    return O2FontGetStemV((O2FontRef)self);
}

CGRect CGFontGetFontBBox(CGFontRef self) {
    return O2FontGetFontBBox((O2FontRef)self);
}

size_t CGFontGetNumberOfGlyphs(CGFontRef self) {
    return O2FontGetNumberOfGlyphs((O2FontRef)self);
}

bool CGFontGetGlyphAdvances(CGFontRef self, const CGGlyph *glyphs, size_t count,
                            int *advances)
{
    return O2FontGetGlyphAdvances((O2FontRef)self, glyphs, count, advances);
}

// The bounding box of each glyph, in glyph space units (as CGFontGetFontBBox gives those of the font). The
// reference says false is returned if the boxes cannot be retrieved for any reason; a glyph that the font does not
// have is such a reason. Every box is set, and an unavailable one is the empty rectangle.
bool CGFontGetGlyphBBoxes(CGFontRef self, const CGGlyph *glyphs, size_t count, CGRect *bboxes) {
    if (self == NULL || (count > 0 && (glyphs == NULL || bboxes == NULL)))
        return false;

    bool result = true;
    size_t numberOfGlyphs = CGFontGetNumberOfGlyphs(self);
    for (size_t i = 0; i < count; i++) {
        if (glyphs[i] >= numberOfGlyphs) {
            bboxes[i] = CGRectZero;
            result = false;
            continue;
        }
        O2Rect bounds = [(O2Font *) self boundingRectForGlyph: glyphs[i]];
        bboxes[i] = CGRectMake(bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height);
    }
    return result;
}

static O2Font_freetype *variableFont(CGFontRef font);

// Private: not declared in Apple's public headers, so not in the CGFont Reference. Both private functions need
// maintainer approval before they are merged (AGENTS.md, sections 7 and 10).
//
// QUIRK: CGFontGetGlyphsForUnichars gives the glyph of each UTF-16 code unit of characters, and 0 where the font has
// no glyph for it; a surrogate is a code unit of its own, so a character beyond the Basic Multilingual Plane gets 0
// for both halves. Undocumented. Evidence: inference only (the weakest tier): the arguments and results are the ones
// that the Cairo Quartz font backend (cairo-quartz-font.c, which looks the function up by name and will not make a
// font without it) relies on; no observation of macOS itself. Affected OS versions: not known.
// Test: coregraphics-font-private-glyph-calls.c
void CGFontGetGlyphsForUnichars(CGFontRef self, const UniChar *characters, CGGlyph *glyphs, size_t count) {
    if (glyphs == NULL)
        return;
    for (size_t i = 0; i < count; i++)
        glyphs[i] = 0;
    O2Font_freetype *font = variableFont(self);
    if (font == nil || characters == NULL)
        return;
    // The const is cast away only because the font's lookup method takes a non-const pointer; it only reads.
    [font getGlyphs: glyphs forCodePoints: (uint16_t *) characters length: (NSInteger) count];
}

// QUIRK: CGFontGetGlyphPath gives the outline of a glyph as a new path (the caller releases it), the em square being
// one unit long, with textTransform applied (NULL for the identity); NULL for a glyph without an outline. The int
// argument is not known to carry anything and is ignored. Undocumented. Evidence: inference only (the weakest tier),
// from the use in the Cairo Quartz font backend (_cairo_quartz_init_glyph_path, which passes a matrix that includes
// the font size and releases the result with CGPathRelease); no observation of macOS itself. Affected OS versions:
// not known. Test: coregraphics-font-private-glyph-calls.c
CGPathRef CGFontGetGlyphPath(CGFontRef self, const CGAffineTransform *textTransform, int unknown, CGGlyph glyph) {
    O2Font_freetype *font = variableFont(self);
    int unitsPerEm = self != NULL ? CGFontGetUnitsPerEm(self) : 0;
    if (font == nil || unitsPerEm <= 0 || glyph >= CGFontGetNumberOfGlyphs(self))
        return NULL;

    CGAffineTransform matrix = CGAffineTransformMakeScale(1.0 / unitsPerEm, 1.0 / unitsPerEm);
    if (textTransform != NULL)
        matrix = CGAffineTransformConcat(matrix, *textTransform);
    return (CGPathRef) [font createOutlinePathForGlyph: glyph transform: (const O2AffineTransform *) &matrix];
}

CGGlyph CGFontGetGlyphWithGlyphName(CGFontRef self, CFStringRef name) {
    return O2FontGetGlyphWithGlyphName((O2FontRef)self, name);
}

CFStringRef CGFontCopyGlyphNameForGlyph(CGFontRef self, CGGlyph glyph) {
    return (CFStringRef) O2FontCopyGlyphNameForGlyph((O2FontRef)self, glyph);
}

CFDataRef CGFontCopyTableForTag(CGFontRef self, uint32_t tag) {
    return (CFDataRef) O2FontCopyTableForTag((O2FontRef)self, tag);
}

CGFontRef _Nullable CGFontCreateWithDataProvider(CGDataProviderRef _Nullable provider)
{
    if (provider == NULL)
        return NULL;
    return (CGFontRef) O2FontCreateWithDataProvider((O2DataProviderRef) provider);
}

CFStringRef const kCGFontVariationAxisName = CFSTR("kCGFontVariationAxisName");
CFStringRef const kCGFontVariationAxisMinValue = CFSTR("kCGFontVariationAxisMinValue");
CFStringRef const kCGFontVariationAxisDefaultValue = CFSTR("kCGFontVariationAxisDefaultValue");
CFStringRef const kCGFontVariationAxisMaxValue = CFSTR("kCGFontVariationAxisMaxValue");

// The name an axis is known by in the CGFont variation APIs: the name of the font's table, else its tag
// (the four characters).
static NSString *variationAxisKey(NSDictionary *axis) {
    NSString *name = [axis objectForKey: @"name"];
    if ([name length] > 0)
        return name;
    uint32_t tag = (uint32_t) [[axis objectForKey: @"tag"] unsignedIntValue];
    char chars[4] = {(char) (tag >> 24), (char) (tag >> 16), (char) (tag >> 8), (char) tag};
    return [[[NSString alloc] initWithBytes: chars length: 4 encoding: NSISOLatin1StringEncoding] autorelease];
}

static O2Font_freetype *variableFont(CGFontRef font) {
    return [(id) font isKindOfClass: [O2Font_freetype class]] ? (O2Font_freetype *) font : nil;
}

// The documented results for a font without variations are NULL. Axes, defaults and the settings come from the
// font file's fvar table through the font backend; the numbers are doubles.
CFArrayRef CGFontCopyVariationAxes(CGFontRef font) {
    NSArray *axes = [variableFont(font) copyVariationAxes];
    if (axes == nil)
        return NULL;
    NSMutableArray *result = [[NSMutableArray alloc] init];
    for (NSDictionary *axis in axes) {
        NSMutableDictionary *info = [[NSMutableDictionary alloc] init];
        [info setObject: variationAxisKey(axis) forKey: (NSString *) kCGFontVariationAxisName];
        [info setObject: [axis objectForKey: @"minimum"] forKey: (NSString *) kCGFontVariationAxisMinValue];
        [info setObject: [axis objectForKey: @"default"] forKey: (NSString *) kCGFontVariationAxisDefaultValue];
        [info setObject: [axis objectForKey: @"maximum"] forKey: (NSString *) kCGFontVariationAxisMaxValue];
        [result addObject: info];
        [info release];
    }
    [axes release];
    return (CFArrayRef) result;
}

CFDictionaryRef CGFontCopyVariations(CGFontRef font) {
    O2Font_freetype *freeType = variableFont(font);
    NSArray *axes = [freeType copyVariationAxes];
    if (axes == nil)
        return NULL;
    NSDictionary *settings = [freeType copyVariationSettings];
    NSMutableDictionary *result = [[NSMutableDictionary alloc] init];
    for (NSDictionary *axis in axes) {
        NSNumber *value = [settings objectForKey: [axis objectForKey: @"tag"]];
        [result setObject: value != nil ? value : [axis objectForKey: @"default"] forKey: variationAxisKey(axis)];
    }
    [settings release];
    [axes release];
    return (CFDictionaryRef) result;
}

CGFontRef CGFontCreateCopyWithVariations(CGFontRef font, CFDictionaryRef variations) {
    if (font == NULL)
        return NULL;
    O2Font_freetype *freeType = variableFont(font);
    NSArray *axes = [freeType copyVariationAxes];
    if (axes == nil || variations == NULL || CFDictionaryGetCount(variations) == 0) {
        [axes release];
        return CGFontRetain(font);
    }
    // Axis names to tags; a name that is not an axis of the font, or a value that is not a number, is skipped.
    NSMutableDictionary *byTag = [[NSMutableDictionary alloc] init];
    for (NSDictionary *axis in axes) {
        id value = [(NSDictionary *) variations objectForKey: variationAxisKey(axis)];
        if ([value isKindOfClass: [NSNumber class]])
            [byTag setObject: value forKey: [axis objectForKey: @"tag"]];
    }
    [axes release];
    CGFontRef result = font;
    if ([byTag count] == 0)
        result = CGFontRetain(font);
    else
        result = (CGFontRef) [freeType copyWithVariation: byTag];
    [byTag release];
    return result;
}

CFArrayRef CGFontCopyTableTags(CGFontRef font) {
    return font ? O2FontCopyTableTags((O2FontRef)font) : NULL;
}

/* Whether the user turned off font smoothing: the AppleFontSmoothing global default, where 0
 * means smoothing is disabled. `defaults write -g AppleFontSmoothing 0` stores a string and
 * `-int 0` a number; both are read. An absent or unparsable value leaves smoothing enabled.
 * Specification: client usage (WebKit declares this SPI) and the user-default convention. */
bool CGFontRenderingGetFontSmoothingDisabled(void) {
    Boolean valid = false;
    CFIndex smoothing = CFPreferencesGetAppIntegerValue(CFSTR("AppleFontSmoothing"),
                                                        kCFPreferencesAnyApplication, &valid);
    return valid && smoothing == 0;
}

/* Private data symbol that Xcode imports. On macOS it is zero in all of its 8 bytes (probe X54). Its meaning is not
 * observable: it is the "zero" of the subpixel quantization steps that Xcode's glyph rendering compares against, and
 * Darling has no quantization. GUESS: a CGFloat. */
const CGFloat CGFontQuantumZero = 0;
