#import <Onyx2D/O2Defines_FreeType.h>
#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Image.h>
#import <Onyx2D/O2MutablePath.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSIndexSet.h>

#ifdef FREETYPE_PRESENT

#ifdef DARLING
#define __linux__
#endif

#import <ft2build.h>
#import FT_FREETYPE_H
#import FT_RENDER_H

#import <fontconfig/fontconfig.h>

#ifdef DARLING
#undef __linux__
#endif

#define O2FONT_GLYPH_CACHE_LIMIT 8192
#define O2FONT_GLYPH_CACHE_BYTES_LIMIT (16 * 1024 * 1024)

@class O2FreeTypeCachedGlyph;

/* The picture of a glyph that a colour font holds as a bitmap (an emoji), and where it goes in font units. */
@interface O2FreeTypeColorGlyph : NSObject {
  @public
    O2ImageRef image;
    O2Rect rect;
}
@end

typedef struct O2FreeTypeGlyphCache O2FreeTypeGlyphCache;

@interface O2Font_freetype : O2Font {
    FT_Face _face;
    NSData *_faceData;
    FT_Encoding _ftEncoding;
    O2Encoding *_macRomanEncoding;
    O2Encoding *_macExpertEncoding;
    O2Encoding *_winAnsiEncoding;
    O2FreeTypeGlyphCache *_glyphCache;
    NSUInteger _glyphCacheBytes;
    // Where the face was opened from, so a copy with other variation settings
    // can open its own face: a font file (host path) and face index, or the
    // font data in _faceData.
    NSString *_sourcePath;
    int _sourceFaceIndex;
    // Tag (NSNumber, the four characters as a 32-bit integer) to value
    // (NSNumber) of the variation axes this font was explicitly set to.
    NSDictionary *_variation;
    uint32_t *_lazyAdvances;
    O2Glyph _asciiGlyphs[128];
    int _asciiGlyphsReady;
    BOOL _hasKerning;
    // The colour emoji font that stands in for Apple Color Emoji: the PostScript name of Apple's it was asked for
    // with, nil for any other font.
    NSString *_emojiName;
    // A face of the bundled system font: its PostScript name, nil for any other font.
    NSString *_systemFaceName;
    double _opticalSize;
    BOOL _explicitOpticalSize;
    BOOL _tabularDigits;
    // O2FreeTypeColorGlyph by glyph and how often its picture was halved.
    NSMutableDictionary *_colorGlyphs;
    // Of _face, which frees it: the size that colour bitmaps are selected in.
    FT_Size _colorSize;
}

- (instancetype) initWithFace: (FT_Face) face;
- (void) useSystemLineMetrics;
- (instancetype) initWithDataProvider: (O2DataProviderRef) provider;
- (instancetype) initWithDataProvider: (O2DataProviderRef) provider
                            faceIndex: (int) faceIndex;

- (FT_Face) face;
/* Whether both draw the same glyphs under the same name: the same face of the same file or data, with the same settings. */
- (BOOL) isSameFaceAs: (O2Font_freetype *) other;
/* The same for fonts that are the same face. */
- (NSUInteger) faceHash;
/* The glyph of a character, the tabular figure for a digit where the font asks for digits of one width. */
- (FT_UInt) glyphForCodePoint: (FT_ULong) code;
/* An owned font of the bundled system font with the optical size of this point size, or nil when this font is not of
 * it, has that optical size already or was given one explicitly. */
- (O2Font_freetype *) copyForPointSize: (CGFloat) size;
/* The glyph of each UTF-16 code unit (a character of the Basic Multilingual Plane): 0 when the font has none. */
- (void) getGlyphs: (O2Glyph *) glyphs forCodePoints: (uint16_t *) codes length: (NSInteger) length;
- (BOOL) hasKerning;
/* Whether the font holds colour bitmaps. Layered outlines (COLR) and SVG glyphs are not among them. */
- (BOOL) hasColorBitmaps;
- (BOOL) hasColorBitmapForGlyph: (O2Glyph) glyph;
/* The colour bitmap of a glyph as a new owned object, its picture less than twice as large as text of that many
 * pixels per em needs where the font has one that large; nil when the glyph has no colour bitmap. */
- (O2FreeTypeColorGlyph *) copyColorGlyph: (O2Glyph) glyph pixelsPerEm: (O2Float) pixelsPerEm;
- (BOOL) getASCIIGlyphs: (O2Glyph *) glyphs
          forCharacters: (const unichar *) characters
                 length: (NSUInteger) length;
/* The outline of a glyph as a new owned path, in font units with the matrix applied to every point (NULL for
 * no transform), or NULL when the glyph has no outline. */
- (O2MutablePathRef) createOutlinePathForGlyph: (O2Glyph) glyph
                                     transform: (const O2AffineTransform *) matrix;

/* A new owned font that opens the same font data as this one (a font made from a data provider) for
 * its own face, or NULL for a font that was opened from a file by name. */
- (O2FontRef) copyOpenedFromData;

/* Variable font support (an OpenType fvar table). The axes are described by
 * dictionaries with the keys @"tag" (NSNumber, the four characters as a 32-bit
 * integer), @"minimum", @"maximum", @"default" (NSNumber double), @"name"
 * (NSString, may be missing) and @"hidden" (NSNumber BOOL). Returns nil when
 * the font has no variation axes. The caller owns the result. */
- (NSArray *) copyVariationAxes;

/* The axes explicitly set on this font, tag to value; an empty dictionary for a
 * variable font at its defaults, nil for a font without variation axes. The
 * caller owns the result. */
- (NSDictionary *) copyVariationSettings;

/* An owned font like this one with the given axes (tag to value) set on top of
 * the current settings. Tags that are not axes of the font are ignored. A
 * setting keeps the value it was given; the face uses it clamped to the axis range. Returns nil when the font has no
 * variation axes or cannot be reopened. */
- (O2Font_freetype *) copyWithVariation: (NSDictionary *) variation;

FT_Face O2FontFreeTypeFace(O2Font_freetype *self);

/* An owned font for one face of font data that holds several: a font
 * collection (TrueType/OpenType) or a font suitcase. Returns NULL for an index
 * outside the data or data that is no font. */
O2FontRef O2FontCreateWithDataProviderAndFaceIndex(O2DataProviderRef provider, int faceIndex);

/* How many faces FreeType finds in font data (1 for a plain font file, 0 for
 * data that is no font). */
long O2FontFaceCountOfData(const void *bytes, size_t length);

FT_Library O2FontSharedFreeTypeLibrary();
FcConfig *O2FontSharedFontConfig();
/* FcFontList, FcFontSort and FcFontMatch on the shared config, under the lock that guards its changes. The caller
 * destroys the result. A caller that holds the NSFontFamily lock may call these; they take no AppKit lock. */
FcFontSet *O2FontListFonts(FcPattern *pattern, FcObjectSet *objects);
FcFontSet *O2FontSortFonts(FcPattern *pattern, FcBool trim, FcResult *result);
FcPattern *O2FontMatchFont(FcPattern *pattern, FcResult *result);
typedef enum {
    O2FontRegistrationSucceeded,
    O2FontRegistrationNotFound,
    O2FontRegistrationUnrecognized,
    O2FontRegistrationAlreadyRegistered,
} O2FontRegistrationResult;

// Adds a font file (or a directory of them) at a guest path to the fonts that
// names resolve to in this process. scope is the CTFontManagerScope value that O2FontScopeOfFontFile reports.
O2FontRegistrationResult O2FontRegisterFontFile(NSString *path, int scope);

/* Disables or enables registered files: a disabled one is not among the fonts. Paths that were not registered
 * are ignored. Returns the guest paths of the files whose state changed. */
NSArray *O2FontSetFontFilesEnabled(NSArray *paths, BOOL enabled);

/* The guest paths of the disabled files that have a face of this PostScript name, in any letter case, also of
 * files that no longer exist. The caller owns the array. */
NSArray *O2FontCopyDisabledFontFilesNamed(NSString *postScriptName);

/* The CTFontManagerScope value of the file at a guest path: that of its registration while enabled (it need
 * not exist any more), else 2 (user) for an installed font file, else 0 (none). */
int O2FontScopeOfFontFile(NSString *path);

/* The scope that the file at a guest path is registered with, 0 (none) if it is not registered or is disabled:
 * unlike O2FontScopeOfFontFile it tells a file registered for the user from an installed one. */
int O2FontRegistrationScopeOfFontFile(NSString *path);

/* Removes files that O2FontRegisterFontFile added, given by any path to them; they need not exist any more.
 * Returns the indexes of the paths that were not registered; a disabled file counts as one and stays. */
NSIndexSet *O2FontUnregisterFontFiles(NSArray *paths);

/* A number that changes whenever the registered font files change. */
NSUInteger O2FontRegistryGeneration(void);

/* Makes a font that was created from font data (O2FontCreateWithDataProvider) resolve by its PostScript
 * name and its full name, compared without regard to case, in O2FontCreateWithFontName for the rest of the
 * process, ahead of the installed fonts. Unrecognized: a font that is not made from data. AlreadyRegistered:
 * this font, or one with the same PostScript name, is registered. NotFound: no font. */
O2FontRegistrationResult O2FontRegisterGraphicsFont(O2FontRef font);

/* Removes a font that O2FontRegisterGraphicsFont registered. NotFound when it was not registered. */
O2FontRegistrationResult O2FontUnregisterGraphicsFont(O2FontRef font);

/* Lists the installed faces whose properties equal all of the non-nil
 * arguments; no substitution takes place. Each element is a dictionary
 * with the NSString keys @"family", @"postScriptName", @"style",
 * @"fullName" and @"path" (any of them may be missing), and the NSNumber keys
 * @"symbolicTraits" (CTFontSymbolicTraits bits) and @"weight" (the scale of kCTFontWeightTrait). The path is the
 * font file as guest code sees it, not fontconfig's host path. The caller
 * owns the returned array. */
NSArray *O2FontCopyInstalledFaces(NSString *family, NSString *postScriptName,
                                  NSString *style, NSString *fullName);

/* As O2FontCopyInstalledFaces, for the faces that support every language of the array of BCP 47
 * tags, as fontconfig's language sets say. A tag that names no language supports nothing. */
NSArray *O2FontCopyInstalledFacesSupportingLanguages(NSArray *languages, NSString *family,
                                                     NSString *postScriptName, NSString *style,
                                                     NSString *fullName);

/* macOS always has a set of font families (Times, Helvetica, Lucida Grande, ...) that
 * applications name without checking that they exist. When family (compared without regard
 * to case) is one of them and no installed family has that name, returns the installed
 * family that stands in for it, chosen by fontconfig as for any other font name. Returns nil
 * for every other name, including installed families and unknown names. The caller owns the
 * returned string. */
NSString *O2FontCopyInstalledFamilyForStandardFamily(NSString *family);
/* Whether the file of an installed font is fixed-pitch: its 'post' table says so, or it stands in for a fixed-pitch font of
 * macOS and its characters have one width. NO for a font made from data. */
BOOL O2FontFileIsFixedPitch(O2FontRef font);
/* Whether a font name has a face: that of an installed or registered font with this PostScript or full name, or the one
 * that stands in for a font every macOS has. Any other name still gives a font, fontconfig's closest match. */
BOOL O2FontHasFaceForName(NSString *name);
NSArray *O2FontCopyStandardFamilyNamesWithStandIn(void);

/* Where no font of Apple's names is installed, the installed colour emoji font is Apple Color Emoji: opened by
 * that name (or by that of its UI variant, .AppleColorEmojiUI) it reports Apple's names. */
BOOL O2FontIsEmojiStandIn(O2FontRef font);
/* That font, as an owned object, when it has a glyph for every code point; NULL when it does not or there is no
 * stand-in. With ui it is the UI variant. */
O2FontRef O2FontCreateEmojiStandInCovering(const uint32_t *codePoints, size_t count, BOOL ui);

// Returns an owned font covering all supplied Unicode scalar values, or nil. The language (a
// BCP 47 tag such as "zh-Hant-TW", or NULL) is passed on to fontconfig, whose configuration
// decides which faces suit it.
// With emoji, only a font with color bitmaps is taken, with or without outlines.
O2FontRef O2FontCreateWithCodePointCoverage(const uint32_t *codePoints,
                                           size_t count, FT_Face baseFace,
                                           const char *language, bool emoji);

/* How a glyph is rendered. The fractional part of the pen position is
 * rendered into the bitmap as one of O2FreeTypeSubpixelSteps(quantized)
 * offsets, so the bitmap's left edge already includes it. */
enum {
    O2FreeTypeGlyphAntialiased = 1, /* 8-bit coverage; otherwise 0 or 255 */
};

typedef struct {
    /* Linear part of the text rendering matrix relative to the upright
     * rendering at the given size, 16.16 as FT_Matrix, y up. Identity
     * for upright text. */
    FT_Fixed xx, xy, yx, yy;
} O2FreeTypeGlyphMatrix;

/* Number of horizontal subpixel offsets a glyph is rendered at. */
NSUInteger O2FreeTypeSubpixelSteps(BOOL quantized);

/* smoothing is the AppleFontSmoothing level 0...3 (0 adds no weight);
 * it has no effect on an aliased glyph. */
- (O2FreeTypeCachedGlyph *) rasterizeGlyph: (O2Glyph) glyph
                                  pointSize: (O2Float) pointSize
                                     matrix: (const O2FreeTypeGlyphMatrix *) matrix
                                    options: (unsigned) options
                                  smoothing: (unsigned) smoothing
                              subpixelIndex: (unsigned) subpixelIndex
                              subpixelSteps: (unsigned) subpixelSteps;

/* Caller must hold @synchronized(self). When *outOwned is YES, caller must
 * release the returned glyph; otherwise it is borrowed from the font's cache
 * until the caller releases @synchronized(self) or calls this function again. */
O2FreeTypeCachedGlyph *O2FontFreeTypeRasterizeGlyphLocked(
        O2Font_freetype *self, O2Glyph glyph, O2Float pointSize,
        const O2FreeTypeGlyphMatrix *matrix, unsigned options,
        unsigned smoothing, unsigned subpixelIndex, unsigned subpixelSteps,
        BOOL *outOwned);

@end

@interface O2FreeTypeCachedGlyph : NSObject {
@public
    FT_Bitmap bitmap;
    NSInteger left;
    NSInteger top;
    FT_Pos advance;
}

- (instancetype) initWithBitmap: (const FT_Bitmap *) bitmap
                            left: (NSInteger) left
                             top: (NSInteger) top
                         advance: (FT_Pos) advance;

@end

#endif
