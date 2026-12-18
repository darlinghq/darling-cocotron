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

// QUIRK: CGFontGetGlyphIdentifiers is an exported CoreGraphics function that has no public declaration.
// Programs import it by name, so the dynamic loader refuses to load them when it is absent. Its parameters
// are not known; black-box calls on macOS 26.7.3 with a CGFontRef and zero-filled or pointer arguments
// all crashed, so no argument layout is claimed here. This definition only provides the symbol and reports
// "nothing" (NULL / false / 0), which every plausible result type reads as no identifiers available.
// Evidence tier: black-box observation (symbol present, arguments undetermined).
// Test: tests/cgfont-glyph-identifiers.m
COREGRAPHICS_EXPORT const void *CGFontGetGlyphIdentifiers(CGFontRef font, ...);
const void *CGFontGetGlyphIdentifiers(CGFontRef font, ...) {
    return NULL;
}

// QUIRK: further exported CoreGraphics font-rendering functions without public declarations. Programs
// import them by name and fail to load without them; their parameters and results are not determined (no
// black-box call has established them), so each reports "nothing available": 0 / NULL. The data symbol
// holds zero.
// Evidence tier: symbol imports only (tier 5, inference). Needs maintainer approval for any further use.
// Test: tests/cgfont-glyph-identifiers.m
COREGRAPHICS_EXPORT long CGFontGetQuantizationLevelWithStyle(CGFontRef font, ...);
long CGFontGetQuantizationLevelWithStyle(CGFontRef font, ...) {
    return 0;
}

COREGRAPHICS_EXPORT long CGFontRenderingGetCustomAntialiasingStyle(void);
long CGFontRenderingGetCustomAntialiasingStyle(void) {
    return 0;
}

COREGRAPHICS_EXPORT const long CGFontQuantumZero;
const long CGFontQuantumZero = 0;

COREGRAPHICS_EXPORT void *CGGlyphBuilderCreate(void *first, ...);
void *CGGlyphBuilderCreate(void *first, ...) {
    return NULL;
}

COREGRAPHICS_EXPORT long CGGlyphBuilderLockBitmaps(void *builder, ...);
long CGGlyphBuilderLockBitmaps(void *builder, ...) {
    return 0;
}

COREGRAPHICS_EXPORT void CGGlyphBuilderUnlockBitmaps(void *builder, ...);
void CGGlyphBuilderUnlockBitmaps(void *builder, ...) {
}

COREGRAPHICS_EXPORT void CGGlyphBuilderRelease(void *builder);
void CGGlyphBuilderRelease(void *builder) {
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
