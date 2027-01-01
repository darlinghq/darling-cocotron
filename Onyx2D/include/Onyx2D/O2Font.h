/* Copyright (c) 2008 Christopher J. W. Lloyd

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
#import <Foundation/NSObject.h>
#import <Onyx2D/O2Geometry.h>

@class O2Font, O2Encoding;

typedef O2Font *O2FontRef;

typedef uint16_t O2Glyph;

#import <Onyx2D/O2Context.h>
#import <Onyx2D/O2DataProvider.h>
//#import <Onyx2D/O2Image.h>

#define O2FONTLOGGINGENABLED 0

#if O2FONTLOGGINGENABLED
#define O2FontLog(format, args...)                                             \
    NSLog(@"%s line: %d | %@", __PRETTY_FUNCTION__, __LINE__,                  \
          [NSString stringWithFormat: format, ##args])
#else
#define O2FontLog(format, args...)
#endif

@class NSData;

typedef enum {
    O2FontPlatformTypeGDI,
    O2FontPlatformTypeFreeType,
} O2FontPlatformType;

@interface O2Font : NSObject {
    O2FontPlatformType _platformType;
    NSString *_name;
    NSCharacterSet *_coveredCharSet;
    O2DataProviderRef _provider;
    NSInteger _unitsPerEm;
    NSInteger _ascent;
    NSInteger _descent;
    NSInteger _leading;
    BOOL _systemLineMetrics;
    NSInteger _capHeight;
    NSInteger _xHeight;
    O2Float _italicAngle;
    O2Float _stemV;
    O2Rect _bbox;
    NSInteger _numberOfGlyphs;
    NSInteger *_advances;
    O2Glyph *_MacRomanEncoding;
}

// Font name mapping : platform specific font class may override
// these methods in a category O2Font(<platformname>) if some
// mapping is needed between the font postscript names and the
// native names used by the platform
+ (NSString *) nativeFontNameForPostscriptName: (NSString *) name;
+ (NSString *) postscriptNameForNativeName: (NSString *) name;
+ (NSString *) postscriptNameForDisplayName: (NSString *) name;
+ (NSString *) displayNameForPostscriptName: (NSString *) name;
+ (NSString *) postscriptNameForFontName: (NSString *) name;

+ (NSArray *) preferredFontNames;
+ (void) setPreferredFontNames: (NSArray *) fontNames;

- initWithFontName: (NSString *) name;
- initWithDataProvider: (O2DataProviderRef) provider;

- (NSString *) copyPostScriptName;
- (NSString *) copyFaceName;
- (BOOL) isBundledSystemFont;
- (NSString *) copyFamilyName;
- (NSString *) copyStyleName;
- (NSString *) copyFullName;
- (CFArrayRef) copyTableTags;
- (NSData *) copyTableForTag: (uint32_t) tag;

- (O2Glyph) glyphWithGlyphName: (NSString *) name;
- (NSString *) copyGlyphNameForGlyph: (O2Glyph) glyph;
- (O2Rect) boundingRectForGlyph: (O2Glyph) glyph;

- (NSCharacterSet *) coveredCharacterSet;

- (O2Float) nativeSizeForSize: (O2Float) size;

- (void) fetchAdvances;
- (BOOL) getGlyphAdvances: (int *) advances
                forGlyphs: (const O2Glyph *) glyphs
                    count: (size_t) count;
// The vertical-layout advance of a glyph in design units (the font's vhea/vmtx
// value), or 0 where the font has no vertical metrics.
- (int) verticalAdvanceForGlyph: (O2Glyph) glyph;

- (O2Encoding *) createEncodingForTextEncoding: (O2TextEncoding) encoding;

O2FontRef O2FontCreateWithFontName(NSString *name);
O2FontRef O2FontCreateWithDataProvider(O2DataProviderRef provider);
O2FontRef O2FontRetain(O2FontRef self);
void O2FontRelease(O2FontRef self);

O2FontPlatformType O2FontGetPlatformType(O2Font *self);
CFStringRef O2FontCopyFullName(O2FontRef self);
CFStringRef O2FontCopyPostScriptName(O2FontRef self);
CFStringRef O2FontCopyFamilyName(O2FontRef self);
CFStringRef O2FontCopyStyleName(O2FontRef self);
int O2FontGetUnitsPerEm(O2FontRef self);
int O2FontGetAscent(O2FontRef self);
int O2FontGetDescent(O2FontRef self);
int O2FontGetLeading(O2FontRef self);
int O2FontGetCapHeight(O2FontRef self);
int O2FontGetXHeight(O2FontRef self);
O2Float O2FontGetItalicAngle(O2FontRef self);
O2Float O2FontGetStemV(O2FontRef self);
O2Rect O2FontGetFontBBox(O2FontRef self);

/* The line metrics of Apple's system font, in units of an em of 2048 (there is no line gap). A font that stands
 * in for the system font reports these instead of the ones of the host's face, whose glyphs it keeps.
 *
 * QUIRK: the values of the system font's ascender and descender are not documented. Evidence: black-box
 * observation through NSFont, CTFont, CGFont and UIFont on macOS 10.14.4 and 26.7.3 (tier 2), the same at every
 * size from 6 to 1000 points and every weight. macOS 26 gives the title bar font a small leading that 10.14
 * does not; the older behaviour, no leading, is followed.
 * Test: tests/appkit-system-font-line-metrics.m */
enum {
    O2FontSystemEm = 2048,
    O2FontSystemAscent = 1980,
    O2FontSystemDescent = 432,
};

/* The kCTFontWeightTrait that macOS gives a font file whose OS/2 usWeightClass is this. Not the NSFontWeight
 * constants, which are the weights of the system font. */
double O2FontWeightTraitForWeightClass(double weightClass);

/* Whether the font is the system font that Darling installs. */
BOOL O2FontIsBundledSystemFont(O2FontRef self);

/* Whether the font stands in for Apple's system font and has its line metrics. */
BOOL O2FontUsesSystemLineMetrics(O2FontRef self);

/* Whether a font name asks for a stand-in of Apple's system font. */
BOOL O2FontIsSystemName(NSString *name);

/* The name under which the installed face with this PostScript name is a stand-in of the system font. */
NSString *O2FontSystemNameForFace(NSString *postScriptName);

/* The PostScript name of the face in a name that O2FontSystemNameForFace() built; any other name unchanged. */
NSString *O2FontFaceNameOfName(NSString *name);
// Ends the name of the system font face whose digits all have one width.
extern NSString *const O2FontTabularDigitsSuffix;

/* The PostScript name of the face that draws the font. For a font that stands in for the system font it differs
 * from the font's PostScript name, which is a system name. The caller owns the string. */
CFStringRef O2FontCopyFaceName(O2FontRef self);

/* The PostScript name of the face that a name of a system font stands for; any other name unchanged. */
NSString *O2FontFaceNameForSystemName(NSString *name);

NSCharacterSet *O2FontGetCoveredCharacterSet(O2FontRef self);

size_t O2FontGetNumberOfGlyphs(O2FontRef self);
BOOL O2FontGetGlyphAdvances(O2FontRef self, const O2Glyph *glyphs, size_t count,
                            int *advances);

BOOL O2FontGetGlyphVerticalAdvances(O2FontRef self, const O2Glyph *glyphs, size_t count,
                                    int *advances);

O2Glyph O2FontGetGlyphWithGlyphName(O2FontRef self, CFStringRef name);
NSString *O2FontCopyGlyphNameForGlyph(O2FontRef self, O2Glyph glyph);

CFArrayRef O2FontCopyTableTags(O2FontRef self);
NSData *O2FontCopyTableForTag(O2FontRef self, uint32_t tag);

uint16_t O2FontUnicodeForGlyphName(CFStringRef name);

@end
