/* Copyright (c) 2006-2007 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import <AppKit/NSFont.h>
#import <AppKit/NSLinkedOnOrAfter.h>
#include "../CoreText/KTDefaultIgnorables.h"
#import <AppKit/NSFontDescriptor.h>
#import <AppKit/NSFontFamily.h>
#import <AppKit/NSFontTypeface.h>
#import <AppKit/NSGraphicsContextFunctions.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSWindow.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/NSByteOrder.h>
#import <Foundation/NSKeyedArchiver.h>
#import <objc/runtime.h>

#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Font_freetype.h>
#import <CoreText/KTFont.h>
#import <AppKit/NSPrivateConstants.h>
#import <CoreText/CTFontSPI.h>

NSNotificationName NSFontSetChangedNotification =
        @"NSFontSetChangedNotification";
NSNotificationName NSAntialiasThresholdChangedNotification =
        @"NSAntialiasThresholdChangedNotification";

// Intel macOS uses the same 11-point semibold system font for sidebar
// group labels across the ordinary sidebar row sizes.
FOUNDATION_EXPORT NSFont *NSSidebarGroupRowFont(void) {
    return [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
}

FOUNDATION_EXPORT char *NSUnicodeToSymbol(const unichar *characters,
                                          NSUInteger length, BOOL lossy,
                                          NSUInteger *resultLength,
                                          NSZone *zone);

#ifndef DARLING
@implementation NSNibFontNameTranslator
// It seems the default mapping should really go to some platform specific place
- (NSString *) translateToNibFontName: (NSString *) name {
    NSString *displayName = [O2Font displayNameForPostscriptName: name];
    if ([displayName isEqual: @"Arial"])
        return [O2Font postscriptNameForDisplayName: @"Helvetica"];
    if ([displayName isEqual: @"Arial Bold"])
        return @"Helvetica-Bold";
    if ([displayName isEqual: @"Arial Italic"])
        return @"Helvetica-Oblique";
    if ([displayName isEqual: @"Arial Bold Italic"])
        return @"Helvetica-BoldOblique";

    if ([displayName isEqual: @"Times New Roman"])
        return @"Times-Roman";
    if ([displayName isEqual: @"Courier New"])
        return @"Courier";

    return name;
}

- (NSString *) translateFromNibFontName: (NSString *) name {
    NSString *displayName = [O2Font displayNameForPostscriptName: name];

    if ([name isEqual: @"Helvetica"])
        return [O2Font postscriptNameForDisplayName: @"Arial"];
    if ([name isEqual: @"Helvetica-Bold"])
        return [O2Font postscriptNameForDisplayName: @"Arial Bold"];
    if ([name isEqual: @"Helvetica-Oblique"])
        return [O2Font postscriptNameForDisplayName: @"Arial Bold"];
    if ([name isEqual: @"Helvetica-BoldOblique"])
        return [O2Font postscriptNameForDisplayName: @"Arial Bold Italic"];

    if ([name isEqual: @"Times-Roman"])
        return [O2Font postscriptNameForDisplayName: @"Times New Roman"];
    if ([name isEqual: @"Ohlfs"])
        return [O2Font postscriptNameForDisplayName: @"Courier New"];
    if ([name isEqual: @"Courier"])
        return [O2Font postscriptNameForDisplayName: @"Courier New"];

    if ([name isEqual: @"LucidaGrande"])
        return [O2Font postscriptNameForDisplayName: @"Arial"];
    if ([name isEqual: @"LucidaGrande-Bold"])
        return [O2Font postscriptNameForDisplayName: @"Arial Bold"];

    // Special fonts used by Xcode 5 when compiling some xibs
    if ([name isEqual: @".LucidaGrandeUI"])
        return [O2Font postscriptNameForDisplayName: @"Arial"];
    if ([name isEqual: @".LucidaGrandeUI-Bold"])
        return [O2Font postscriptNameForDisplayName: @"Arial Bold"];

    if ([name isEqual: @"HelveticaNeue-CondensedBold"])
        return [O2Font postscriptNameForDisplayName: @"Arial"];
    if ([name isEqual: @"HelveticaNeue-Bold"])
        return [O2Font postscriptNameForDisplayName: @"Arial"];
    if ([name isEqual: @"HelveticaNeue-Regular"])
        return [O2Font postscriptNameForDisplayName: @"Arial"];

    return name;
}

@end
#endif

static const CGFloat identityFontMatrix[6] = { 1, 0, 0, 1, 0, 0 };
const CGFloat *NSFontIdentityMatrix = identityFontMatrix;

@interface NSFont (CoreTextFonts)
+ (NSFont *) _fontWithCoreTextFont: (CTFontRef) ctFont;
+ (NSFont *) _fontWithCoreTextFont: (CTFontRef) ctFont
                              name: (NSString *) name
                          encoding: (NSStringEncoding) encoding;
@end

@interface NSFont (SystemStandIn)
- (BOOL) _isSystemStandIn;
@end

@implementation NSFont

#ifndef DARLING
static NSNibFontNameTranslator *_nibFontTranslator = nil;
#endif

// The cache of fonts made by name. It does not keep its fonts alive: each entry
// is a zeroing weak reference, which the runtime clears as the font dies, so a
// lookup never returns a dying font. The entries are allocated one by one because
// a weak reference must not be moved.
static NSUInteger _fontCacheCapacity = 0;
static NSUInteger _fontCacheSize = 0;
static id **_fontCache = NULL;

static NSLock *_cacheLock = nil;

+ (void) initialize {
    if (self == [NSFont class]) {
        _fontCacheCapacity = 4;
        _fontCacheSize = 0;
        _fontCache = malloc(sizeof(id *) * _fontCacheCapacity);
#ifndef DARLING
        _nibFontTranslator = [[NSNibFontNameTranslator alloc] init];
#endif
        _cacheLock = [[NSLock alloc] init];
    }
}

+ (NSFont *) cachedFontWithName: (NSString *) name size: (CGFloat) size {
    NSFont *font = nil;
    [_cacheLock lock];
    for (NSUInteger i = 0; i < _fontCacheSize; i++) {
        // Retained and autoreleased, or nil.
        NSFont *check = objc_loadWeak(_fontCache[i]);

        if (check != nil && [[check fontName] isEqualToString: name] &&
            [check pointSize] == size) {
            font = check;
            break;
        }
    }
    [_cacheLock unlock];
    return font;
}

+ (void) addFontToCache: (NSFont *) font {

    if (font == nil) {
        return;
    }
    NSUInteger i;

    [_cacheLock lock];
    for (i = 0; i < _fontCacheSize; i++) {
        if (objc_loadWeak(_fontCache[i]) == nil) {
            objc_storeWeak(_fontCache[i], font);
            [_cacheLock unlock];
            return;
        }
    }

    if (_fontCacheSize >= _fontCacheCapacity) {
        _fontCacheCapacity *= 2;
        _fontCache = realloc(_fontCache, sizeof(id *) * _fontCacheCapacity);
    }
    id *entry = calloc(1, sizeof(id));
    objc_storeWeak(entry, font);
    _fontCache[_fontCacheSize++] = entry;
    [_cacheLock unlock];
}

// The sizes of the system, small system and label fonts of the Human Interface
// Guidelines (13, 11 and 10 points), as macOS 10.14.4 and 26.7.3 report them.
+ (CGFloat) systemFontSize {
    return 13.0;
}

+ (CGFloat) smallSystemFontSize {
    return 11.0;
}

+ (CGFloat) labelFontSize {
    return 10.0;
}

+ (CGFloat) systemFontSizeForControlSize: (NSControlSize) size {
    switch (size) {
    default:
    case NSRegularControlSize:
        return 13.0;

    case NSSmallControlSize:
        return 11.0;

    case NSMiniControlSize:
        return 9.0;
    }
}

// The font factory methods take 0 or a negative size to mean the default size
// of the font they return.
static CGFloat sizeOrDefault(CGFloat size, CGFloat defaultSize) {
    return size > 0 ? size : defaultSize;
}

+ (NSFont *) _uiFontOfType: (CTFontUIFontType) type
                      size: (CGFloat) size
              fallbackName: (NSString *) fallbackName
{
    NSFont *result = nil;
    CTFontRef ctFont = CTFontCreateUIFontForLanguage(type, size, nil);
    if (ctFont) {
        NSString *name = (NSString *) CTFontCopyFullName(ctFont);

        size = CTFontGetSize(ctFont);

        result = [NSFont fontWithName: name size: size];

        [ctFont release];
        [name release];
    } else {
        result = [NSFont fontWithName: [O2Font postscriptNameForDisplayName:
                                                       fallbackName]
                                 size: size];
    }
    O2FontLog(@"asked for type: %d got font: %@", type, result);
    return result;
}

+ (NSFont *) boldSystemFontOfSize: (CGFloat) size {
    NSFont *font = [self systemFontOfSize: size];
    return [[NSFontManager sharedFontManager] convertFont: font
                                              toHaveTrait: NSBoldFontMask];
}

+ (NSFont *) controlContentFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontControlContentFontType
                          size: sizeOrDefault(size, 12.0)
                  fallbackName: @"San Francisco"];
}

+ (NSFont *) labelFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontLabelFontType
                          size: sizeOrDefault(size, [self labelFontSize])
                  fallbackName: @"San Francisco"];
}

// QUIRK: menuFontOfSize: with size 0 gives 13 points, while the menu item UI font
// type of Core Text defaults to 14; menuBarFontOfSize: gives 14 on 10.14 (13 on
// macOS 26; we follow 10.14). Not documented. Evidence: black-box observation
// on macOS 10.14.4 and 26.7.3 (tier 2), probe mac-probes/aqua-metric-followups.m
// of the research notes. Test: appkit-font-default-sizes.m (test_quirk_menu_fonts)
+ (NSFont *) menuFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontMenuItemFontType
                          size: sizeOrDefault(size, 13.0)
                  fallbackName: @"San Francisco"];
}

+ (NSFont *) menuBarFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontMenuTitleFontType
                          size: sizeOrDefault(size, 14.0)
                  fallbackName: @"San Francisco"];
}

+ (NSFont *) messageFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontSystemFontType
                          size: sizeOrDefault(size, [self systemFontSize])
                  fallbackName: @"San Francisco"];
}

// QUIRK: the palette and tool tip fonts default to 11 points. Not documented.
// Evidence: black-box observation on macOS 10.14.4 and 26.7.3 (tier 2), probe
// mac-probes/aqua-metric-followups.m of the research notes.
// Test: appkit-font-default-sizes.m (test_quirk_palette_tooltip_fonts)
+ (NSFont *) paletteFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontPaletteFontType
                          size: sizeOrDefault(size, 11.0)
                  fallbackName: @"San Francisco"];
}

// QUIRK: the private toolbar label fonts are the system font, 11 points, and 10
// for the small size mode (NSToolbarSizeModeSmall). Tier 2 (black-box), macOS 26.
// Test: tests/appkit-private-messages.m
+ (CGFloat) toolbarLabelFontSizeForToolbarSize: (NSUInteger) sizeMode {
    return sizeMode == 2 ? 10.0 : 11.0;
}

+ (NSFont *) toolbarLabelFontOfSize: (CGFloat) size {
    return [self systemFontOfSize: sizeOrDefault(size, 11.0)];
}

+ (NSFont *) systemFontOfSize: (CGFloat) size {
    return [self messageFontOfSize: size];
}

// QUIRK: private; an app was seen to send it. It answers the system font of the light weight, with size 0 or less as the
// system font size: Tier 2 (black-box), macOS 26, tests/appkit-light-system-font.m
+ (NSFont *) _lightSystemFontOfSize: (CGFloat) size {
    return [self systemFontOfSize: size weight: NSFontWeightLight];
}

static NSFont *nsFontFromCoreTextFont(CTFontRef ctFont) {
    if (ctFont == NULL)
        return nil;
    NSDictionary *variation = [(NSDictionary *) CTFontCopyVariation(ctFont) autorelease];
    if ([variation count] > 0)
        return [NSFont _fontWithCoreTextFont: (CTFontRef) [(id) ctFont autorelease]];
    NSString *psName = [(NSString *) CTFontCopyPostScriptName(ctFont) autorelease];
    CGFloat resolvedSize = CTFontGetSize(ctFont);
    CFRelease(ctFont);
    return psName != nil ? [NSFont fontWithName: psName size: resolvedSize] : nil;
}

static NSFont *fontInFamilyWithWeight(NSString *family, CGFloat size, NSFontWeight weight) {
    if (family == nil)
        return nil;
    NSDictionary *traits = [NSDictionary dictionaryWithObject: [NSNumber numberWithDouble: weight]
                                                       forKey: (NSString *) kCTFontWeightTrait];
    NSDictionary *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
            family, (NSString *) kCTFontFamilyNameAttribute,
            traits, (NSString *) kCTFontTraitsAttribute,
            [NSNumber numberWithDouble: size], (NSString *) kCTFontSizeAttribute,
            nil];
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
    if (descriptor == NULL)
        return nil;
    CTFontRef ctFont = CTFontCreateWithFontDescriptor(descriptor, size, NULL);
    CFRelease(descriptor);
    return nsFontFromCoreTextFont(ctFont);
}

+ (NSFont *) systemFontOfSize: (CGFloat) size weight: (NSFontWeight) weight {
    size = sizeOrDefault(size, [self systemFontSize]);
    if (fabs(weight - NSFontWeightRegular) < 1e-6)
        return [self systemFontOfSize: size];
    NSFont *weighted = fontInFamilyWithWeight(@"San Francisco", size, weight);
    if (weighted != nil)
        return weighted;
    if (weight >= NSFontWeightSemibold)
        return [self boldSystemFontOfSize: size];
    return [self systemFontOfSize: size];
}

+ (NSFont *) systemFontOfSize: (CGFloat) size weight: (NSFontWeight) weight width: (NSFontWidth) width {
    NSFont *font = [self systemFontOfSize: size weight: weight];
    if (width == 0)
        return font;

    NSFontDescriptor *descriptor = [font fontDescriptor];
    NSMutableDictionary *traits = [NSMutableDictionary dictionaryWithDictionary: [descriptor objectForKey: NSFontTraitsAttribute]];
    [traits setObject: [NSNumber numberWithDouble: width] forKey: NSFontWidthTrait];
    descriptor = [descriptor fontDescriptorByAddingAttributes:
                  [NSDictionary dictionaryWithObject: traits forKey: NSFontTraitsAttribute]];
    // Core Text can fall back to the available face if the system family lacks the requested width.
    return [self fontWithDescriptor: descriptor size: [font pointSize]] ?: font;
}

+ (NSFont *) _monospacedFaceOfSize: (CGFloat) size
                                 weight: (NSFontWeight) weight {
    NSFont *font = [self userFixedPitchFontOfSize: size];
    if (font == nil || fabs(weight - NSFontWeightRegular) < 1e-6)
        return font;
    NSString *family = [(NSString *) CTFontCopyFamilyName((CTFontRef) font) autorelease];
    if (family == nil)
        family = [font familyName];
    NSFont *weighted = fontInFamilyWithWeight(family, [font pointSize], weight);
    if (weighted != nil)
        return weighted;
    if (weight >= NSFontWeightSemibold)
        font = [[NSFontManager sharedFontManager] convertFont: font
                                                  toHaveTrait: NSBoldFontMask];
    return font;
}

// The fixed pitch face of the wanted weight as a stand-in of the system's monospaced font.
+ (NSFont *) monospacedSystemFontOfSize: (CGFloat) size
                                 weight: (NSFontWeight) weight {
    size = sizeOrDefault(size, [self systemFontSize]);
    NSFont *face = [self _monospacedFaceOfSize: size weight: weight];
    CGFontRef graphicsFont = CTFontCopyGraphicsFont((CTFontRef) face, NULL);
    NSString *faceName = [(NSString *) O2FontCopyFaceName((O2FontRef) graphicsFont) autorelease];
    CGFontRelease(graphicsFont);
    NSFont *system = faceName != nil ? [NSFont fontWithName: O2FontSystemNameForFace(faceName) size: size] : nil;
    return system != nil ? system : face;
}

+ (NSFont *) monospacedDigitSystemFontOfSize: (CGFloat) size
                                      weight: (NSFontWeight) weight {
    NSFont *font = [self systemFontOfSize: size weight: weight];
    // The system font's digits are proportional; the face with digits of one width has a name of its own. Any other
    // stand-in of the system font is answered as it is.
    CGFontRef graphicsFont = CTFontCopyGraphicsFont((CTFontRef) font, NULL);
    NSString *faceName = [(NSString *) O2FontCopyFaceName((O2FontRef) graphicsFont) autorelease];
    CGFontRelease(graphicsFont);
    NSFont *tabular = faceName == nil ? nil : [NSFont
            fontWithName: [NSString stringWithFormat: @".AppleSystemUIFont/%@%@", faceName, O2FontTabularDigitsSuffix]
                    size: [font pointSize]];
    return tabular != nil ? tabular : font;
}

+ (NSFont *) preferredFontForTextStyle: (NSFontTextStyle) style
                               options: (NSDictionary<NSFontTextStyleOptionKey, id> *) options {
    (void) options;
    CGFloat size = 0;
    NSFontWeight weight = NSFontWeightRegular;

    if (style != nil) {
        size = CTFontDescriptorGetTextStyleSize((CFStringRef) style, NULL,
                                                kCTFontTextStylePlatformMac, &weight, NULL);
        // CoreText's text-style table does not include Callout; macOS HIG defines it as 12pt regular.
        if (size <= 0 && [style isKindOfClass: [NSString class]] &&
            [style isEqualToString: NSFontTextStyleCallout]) {
            size = 12.0;
            weight = NSFontWeightRegular;
        }
    }
    if (size <= 0) {
        // A nil or unknown style: 12 points regular (macOS 26.7.3, black box; not systemFontSize, which is 13).
        size = 12.0;
        weight = NSFontWeightRegular;
    }
    return [self systemFontOfSize: size weight: weight];
}

// GUESS, not in the public documentation: a private class method an app was seen to send; the signature is unverified.
// Answered as the style's preferred font with the traits added to the ones it has, or that font if no such face exists.
+ (NSFont *) preferredFontForTextStyle: (NSFontTextStyle) style
                  addingSymbolicTraits: (NSFontSymbolicTraits) traits {
    NSFont *font = [self preferredFontForTextStyle: style options: nil];
    NSFontDescriptor *descriptor = [[font fontDescriptor]
            fontDescriptorWithSymbolicTraits: [[font fontDescriptor] symbolicTraits] | traits];
    NSFont *result = [NSFont fontWithDescriptor: descriptor size: [font pointSize]];
    return result != nil ? result : font;
}

// The title bar font is the window title UI font: regular, 13 points by default
// (macOS 10.14.4).
+ (NSFont *) titleBarFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontWindowTitleFontType
                          size: sizeOrDefault(size, [self systemFontSize])
                  fallbackName: @"San Francisco"];
}

+ (NSFont *) toolTipsFontOfSize: (CGFloat) size {
    return [self _uiFontOfType: kCTFontToolTipFontType
                          size: sizeOrDefault(size, 11.0)
                  fallbackName: @"San Francisco"];
}

// The font a user default names, at the asked size or else at the size the second default gives or the usual one. The
// usual font serves when the name is not set, or -fontWithName:size: has no font for it.
static NSFont *userFontFromDefaults(CGFloat size, NSString *nameKey, NSString *sizeKey, NSString *usualName,
                                    CGFloat usualSize) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    CGFloat preferred = [defaults floatForKey: sizeKey];
    size = sizeOrDefault(size, preferred > 0 ? preferred : usualSize);
    NSString *name = [defaults stringForKey: nameKey];
    NSFont *font = [name length] > 0 ? [NSFont fontWithName: name size: size] : nil;
    return font != nil ? font : [NSFont fontWithName: usualName size: size];
}

// QUIRK: the user font is Helvetica, 12 points unless a size is asked for, and the user defaults NSFont and NSFontSize
// replace the face and that size; NSFixedPitchFont and NSFixedPitchFontSize do the same for the fixed pitch font. The
// documentation gives neither the face nor the keys' effect. Evidence: black-box observation on macOS 10.14.4 and 27.3
// of the two methods and of a new rich NSTextView's typing font (tier 2). Test: appkit-user-font.m
+ (NSFont *) userFontOfSize: (CGFloat) size {
    return userFontFromDefaults(size, @"NSFont", @"NSFontSize", @"Helvetica", 12.0);
}

// QUIRK: the fixed pitch user font is Menlo at 11 points, and Monaco at 10 points for a program linked against an SDK
// older than 10.8. This differs from Core Text's fixed pitch UI font type. Not documented. Evidence: black-box observation
// on macOS 10.14.4 and 27.3 of one program linked against SDK versions 10.5 to 27 (tier 2).
// Test: appkit-user-font.m, appkit-font-default-sizes.m (test_quirk_user_fonts)
+ (NSFont *) userFixedPitchFontOfSize: (CGFloat) size {
    BOOL menlo = NSProgramLinkedOnOrAfterSDK(NS_SDK_VERSION_MACOSX_10_8);
    NSString *name = menlo ? @"Menlo-Regular" : @"Monaco";
    return userFontFromDefaults(size, @"NSFixedPitchFont", @"NSFixedPitchFontSize", name, menlo ? 11.0 : 10.0);
}

static void setUserFontInDefaults(NSFont *value, NSString *nameKey, NSString *sizeKey) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (value == nil) {
        [defaults removeObjectForKey: nameKey];
        [defaults removeObjectForKey: sizeKey];
        return;
    }
    NSString *name = [value fontName];
    if ([name length] > 0)
        [defaults setObject: name forKey: nameKey];
    else
        [defaults removeObjectForKey: nameKey];
    if ([value pointSize] > 0)
        [defaults setFloat: (float) [value pointSize] forKey: sizeKey];
    else
        [defaults removeObjectForKey: sizeKey];
}

+ (void) setUserFont: (NSFont *) value {
    setUserFontInDefaults(value, @"NSFont", @"NSFontSize");
}

+ (void) setUserFixedPitchFont: (NSFont *) value {
    setUserFontInDefaults(value, @"NSFixedPitchFont", @"NSFixedPitchFontSize");
}

+ (NSArray *) preferredFontNames {
    return [O2Font preferredFontNames];
}

+ (void) setPreferredFontNames: (NSArray *) fontNames {
    [O2Font setPreferredFontNames: fontNames];
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding]) {
#ifndef DARLING
        [coder encodeObject: [[NSFont nibFontTranslator]
                                     translateToNibFontName: _name]
                     forKey: @"NSName"];
#else
        [coder encodeObject: _name forKey: @"NSName"];
#endif
        [coder encodeFloat: _pointSize forKey: @"NSSize"];
        // The matrix, which has the size in it, is archived as six big-endian floats when the size does not tell it.
        const CGFloat *matrix = NS_EXTRA(NSFont, self)->_matrix;
        if (matrix[0] != _pointSize || matrix[1] != 0 || matrix[2] != 0 || matrix[3] != _pointSize || matrix[4] != 0 || matrix[5] != 0) {
            uint32_t floats[6];
            for (int i = 0; i < 6; i++) {
                union {
                    float flt;
                    uint32_t dword;
                } value;
                value.flt = (float) matrix[i];
                floats[i] = NSSwapHostIntToBig(value.dword);
            }
            [coder encodeBytes: (const uint8_t *) floats length: sizeof(floats) forKey: @"NSMatrix"];
        }
        if ([self isVertical])
            [coder encodeObject: [self fontDescriptor] forKey: @"NSDescriptor"];
    } else {
        [NSException raise: NSInvalidArgumentException
                    format: @"%@ can not encodeWithCoder:%@", [self class],
                            [coder class]];
    }
}

- initWithCoder: (NSCoder *) coder {
    NSString *name;
    CGFloat size;
    CGFloat matrix[6];
    BOOL hasMatrix = NO, vertical = NO;

    if ([coder allowsKeyedCoding]) {
        NSKeyedUnarchiver *keyed = (NSKeyedUnarchiver *) coder;
        NSString *fontName = [keyed decodeObjectOfClass: [NSString class] forKey: @"NSName"];
#ifndef DARLING
        name = [[NSFont nibFontTranslator] translateFromNibFontName: fontName];
#else
        name = fontName;
#endif
        size = [keyed decodeFloatForKey: @"NSSize"];
        // int                flags=[keyed decodeIntForKey:@"NSfFlags"]; // ?
        NSUInteger matrixLen;
        const uint32_t *matrixBytes =
                (const uint32_t *) [keyed decodeBytesForKey: @"NSMatrix"
                                             returnedLength: &matrixLen];

        hasMatrix = matrixBytes != NULL && matrixLen >= 6 * sizeof(float);
        NSFontDescriptor *descriptor = [keyed decodeObjectOfClass: [NSFontDescriptor class] forKey: @"NSDescriptor"];
        vertical = ([descriptor symbolicTraits] & kCTFontVerticalTrait) != 0;
        if (hasMatrix) {
            for (int i = 0; i < 6; i++) {
                union {
                    uint32_t dword;
                    float flt;
                } ff;

                ff.dword = NSSwapBigIntToHost(matrixBytes[i]);
                matrix[i] = ff.flt;
            }
        }
    } else {
        NSInteger version = [coder versionForClassName: @"NSFont"];

        unsigned int fFlags = 0;
        bool f2;
        unsigned int fx;
        if (version >= 21) {
            // The name is a property list; four separate byte reads follow the size.
            name = [coder decodePropertyList];

            float flt;
            char byteFx = 0, byteFlags = 0, byteF2 = 0, byteF3 = 0;
            [coder decodeValuesOfObjCTypes: "f", &flt];
            [coder decodeValuesOfObjCTypes: "c", &byteFx];
            fx = byteFx != 0;

            [coder decodeValuesOfObjCTypes: "c", &byteFlags];
            fFlags = (unsigned char) byteFlags;
            fFlags <<= 13;

            [coder decodeValuesOfObjCTypes: "c", &byteF2];
            f2 = byteF2 != 0;
            [coder decodeValuesOfObjCTypes: "c", &byteF3];

            fFlags |= ((unsigned char) byteF3) << 1;

            size = flt;
            if (![name isKindOfClass: [NSString class]])
                [NSException raise: NSInvalidArgumentException format: @"NSFont: the archived font has no name"];
        } else {
            char *nameStr = NULL;
            float flt;
            unsigned short flags1, flags2;

            [coder decodeValuesOfObjCTypes: (version == 2) ? "%fss" : "*fss",
                                            &nameStr, &flt, &flags1, &flags2];

            if (nameStr == NULL)
                [NSException raise: NSInvalidArgumentException format: @"NSFont: the archived font has no name"];
            name = [NSString stringWithCString: nameStr
                                      encoding: NSASCIIStringEncoding];
            free(nameStr);

            fFlags = ((unsigned) flags2 & 4) << 11;
            fFlags |= (flags2 >> 8) & 0x1E;

            fx = flags2 & 1;
            f2 = ((unsigned) flags2 >> 1) & 1;

            size = flt;
        }

        if (!(fFlags & 0x2000)) {
            if (f2) {
                // TODO: Do some transform of flt
                // D0189
            } else {
                float transform[6];
                [coder decodeArrayOfObjCType: "f" count: 6 at: transform];
                for (int i = 0; i < 6; i++)
                    NS_EXTRA(NSFont, self)->_matrix[i] = transform[i];
            }
        }

        if (fx != 0)
            [coder decodeValuesOfObjCTypes: "i", &fx];
    }

    [self release];
    NSFont *realFont = hasMatrix ? [NSFont fontWithName: name matrix: matrix] : [NSFont fontWithName: name size: size];
    if (vertical)
        realFont = [realFont verticalFont];

    O2FontLog(@"coded font name: %@ translated font name: %@ rendered font: %@",
              fontName, name, realFont);
    return [realFont retain];
}

- (id) _initWithName: (NSString *) name
                size: (CGFloat) size
              matrix: (const CGFloat *) matrix
            ctMatrix: (CGAffineTransform *) ctMatrix
              cached: (BOOL) cached
{
    _name = [name copy];
    _pointSize = size;
    for (NSInteger i = 0; i < 6; i++)
        NS_EXTRA(NSFont, self)->_matrix[i] = matrix[i];

    if ([_name isEqualToString: @"Symbol"])
        NS_EXTRA(NSFont, self)->_encoding = NSSymbolStringEncoding;
    else
        NS_EXTRA(NSFont, self)->_encoding = NSUnicodeStringEncoding;

    NS_EXTRA(NSFont, self)->_cgFont = CGFontCreateWithFontName((CFStringRef) _name);
    if (NS_EXTRA(NSFont, self)->_cgFont) {
        NS_EXTRA(NSFont, self)->_ctFont = CTFontCreateWithGraphicsFont(
                NS_EXTRA(NSFont, self)->_cgFont, _pointSize, ctMatrix, NULL);
        // The system font's CTFont may draw with another graphics font, one for its size.
        CGFontRelease(NS_EXTRA(NSFont, self)->_cgFont);
        NS_EXTRA(NSFont, self)->_cgFont = CTFontCopyGraphicsFont(NS_EXTRA(NSFont, self)->_ctFont, NULL);
        // Apple Color Emoji is asked for by its family name too; the font's name is its PostScript name.
        if (O2FontIsEmojiStandIn((O2FontRef) NS_EXTRA(NSFont, self)->_cgFont)) {
            [_name release];
            _name = (NSString *) CGFontCopyPostScriptName(NS_EXTRA(NSFont, self)->_cgFont);
        }
        if (cached)
            [[self class] addFontToCache: self];
        O2FontLog(@"name: %@ _cgFont: %@ _ctFont: %@", name, NS_EXTRA(NSFont, self)->_cgFont,
                  NS_EXTRA(NSFont, self)->_ctFont);
    } else {
        [self release];
        self = nil;
    }
    return self;
}

- (id) initWithName: (NSString *) name size: (CGFloat) size {
    const CGFloat matrix[6] = { size, 0, 0, size, 0, 0 };
    return [self _initWithName: name size: size matrix: matrix ctMatrix: NULL cached: YES];
}

// The point size of a font made from a matrix is its vertical scale, matrix[3],
// and the translation part of the matrix is not kept (observed on macOS 10.14.4
// and 26.7.3; test: tests/appkit-font-matrix-and-monospaced-size.m).
- (id) initWithName: (NSString *) name matrix: (const CGFloat *) matrix {
    CGFloat stored[6] = { matrix[0], matrix[1], matrix[2], matrix[3], 0, 0 };
    CGFloat size = matrix[3];
    // CoreText applies the transform on top of the size, so hand it the
    // matrix relative to the size.
    CGAffineTransform ctMatrix = CGAffineTransformIdentity;
    BOOL scaled = isfinite(size) && size != 0 && isfinite(matrix[0]) &&
                  isfinite(matrix[1]) && isfinite(matrix[2]);
    if (scaled)
        ctMatrix = CGAffineTransformMake(matrix[0] / size, matrix[1] / size,
                                         matrix[2] / size, 1, 0, 0);
    return [self _initWithName: name
                          size: size
                        matrix: stored
                      ctMatrix: scaled ? &ctMatrix : NULL
                        cached: NO];
}

- (void) dealloc {
    [_name release];
    if (NS_EXTRA_ALLOCATED(NSFont, self)) {
        CGFontRelease(NS_EXTRA(NSFont, self)->_cgFont);
        [NS_EXTRA(NSFont, self)->_ctFont release];
        for (NSInteger i = 0; i < 4; i++)
            [NS_EXTRA(NSFont, self)->_screenFonts[i] release];
    }
    NS_EXTRA_FREE(NSFont, self);
    [super dealloc];
}

// A size of 0 or less asks for the default size, 12 points (as on macOS 10.14.4
// and 26.7.3). Test: tests/appkit-font-default-size.m
//
// QUIRK: a nil name gives nil and does not raise. The documentation does not say
// what a nil name does. Evidence: black-box observation on macOS 10.14.4 and
// 26.7.3 (tier 2), for every size. Test: tests/appkit-font-nil-name.m
+ (NSFont *) fontWithName: (NSString *) name size: (CGFloat) size {
    NSFont *result;

    if (name == nil)
        return nil;

    size = sizeOrDefault(size, 12.0);

    // Name can be PS name or a display name - internally we want a PS name -
    // that's what Cocoa is doing
    name = [O2Font postscriptNameForFontName: name];

    result = [self cachedFontWithName: name size: size];

    if (result == nil) {
        result = [[[NSFont alloc] initWithName: name size: size] autorelease];
    }

    return result;
}

+ (NSFont *) fontWithName: (NSString *) name matrix: (const CGFloat *) matrix {
    static const CGFloat identity[6] = { 1, 0, 0, 1, 0, 0 };

    // A nil name gives nil, not an exception (macOS 10.14.4 and 26.7.3).
    if (name == nil)
        return nil;

    const CGFloat *m = (matrix != NULL) ? matrix : identity;
    if (m[3] > 0 && m[0] == m[3] && m[1] == 0 && m[2] == 0)
        return [self fontWithName: name size: m[3]];

    name = [O2Font postscriptNameForFontName: name];
    return [[[NSFont alloc] initWithName: name matrix: m] autorelease];
}

// A size of 0 or less asks for the descriptor's size, and for the default
// size when the descriptor has none (as on macOS 10.14.4 and 26.7.3).
// Test: tests/appkit-font-default-size.m
+ (NSFont *) fontWithDescriptor: (NSFontDescriptor *) descriptor
                           size: (CGFloat) size
{
    if (descriptor == nil)
        return nil;

    size = sizeOrDefault(size, [descriptor pointSize]);
    size = sizeOrDefault(size, 12.0);

    CTFontRef ctFont = CTFontCreateWithFontDescriptor((CTFontDescriptorRef) descriptor, size, NULL);
    NSFont *font = nsFontFromCoreTextFont(ctFont);
    if (font != nil)
        return font;

    NSLog(@"unable to match font descriptor: %@", descriptor);
    return nil;
}

+ (NSFont *) fontWithDescriptor: (NSFontDescriptor *) descriptor
                           size: (CGFloat) size
                  textTransform: (NSAffineTransform *) transform
{
    NSFont *font = [self fontWithDescriptor: descriptor size: size];
    if (font == nil || transform == nil)
        return font;
    // As in a font's matrix, the size is part of the transform: it replaces that of the descriptor.
    NSAffineTransformStruct values = [transform transformStruct];
    CGFloat matrix[6] = {values.m11, values.m12, values.m21, values.m22, values.tX, values.tY};
    if (matrix[3] > 0 && matrix[0] == matrix[3] && matrix[1] == 0 && matrix[2] == 0)
        return [self fontWithDescriptor: descriptor size: matrix[3]];
    return [self fontWithName: [font fontName] matrix: matrix];
}

+ (NSFont *) fontWithDescriptor: (NSFontDescriptor *) descriptor
                  textTransform: (NSAffineTransform *) transform {
    return [self fontWithDescriptor: descriptor size: 0 textTransform: transform];
}

- (NSFont *) fontWithSize: (CGFloat) fontSize {
    BOOL requestedPositive = (fontSize > 0);
    CGFloat targetSize = requestedPositive ? fontSize : _pointSize;
    BOOL sameSize = !requestedPositive || targetSize == _pointSize;
    if (!NS_EXTRA(NSFont, self)->_isScreenFont && sameSize)
        return self;

    CTFontRef ctFont = NS_EXTRA(NSFont, self)->_ctFont;
    if (ctFont != NULL) {
        CTFontRef source = ctFont;
        CTFontRef copied = NULL;
        if (!sameSize) {
            copied = CTFontCreateCopyWithAttributes(ctFont, targetSize, &CGAffineTransformIdentity, NULL);
            if (copied != NULL)
                source = copied;
        }
        NSFont *result = [NSFont _fontWithCoreTextFont: source
                                                  name: _name
                                              encoding: NS_EXTRA(NSFont, self)->_encoding];
        if (copied != NULL)
            CFRelease(copied);
        if (result != nil) {
            if (sameSize) {
                result->_pointSize = _pointSize;
                memcpy(NS_EXTRA(NSFont, result)->_matrix, NS_EXTRA(NSFont, self)->_matrix,
                       sizeof(NS_EXTRA(NSFont, self)->_matrix));
            }
            return result;
        }
    }

    NSFont *result = [NSFont fontWithName: _name size: targetSize];
    return result != nil ? result : self;
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (CGFloat) pointSize {
    return _pointSize;
}

- (NSString *) fontName {
    return _name;
}

- (const CGFloat *) matrix {
    return NS_EXTRA(NSFont, self)->_matrix;
}

- (NSAffineTransform *) textTransform {
    NSAffineTransform *result = [NSAffineTransform transform];
    NSAffineTransformStruct fields = {
            NS_EXTRA(NSFont, self)->_matrix[0], NS_EXTRA(NSFont, self)->_matrix[1], NS_EXTRA(NSFont, self)->_matrix[2],
            NS_EXTRA(NSFont, self)->_matrix[3], NS_EXTRA(NSFont, self)->_matrix[4], NS_EXTRA(NSFont, self)->_matrix[5],
    };

    [result setTransformStruct: fields];

    return result;
}

- (NSFontRenderingMode) renderingMode {
    return NS_EXTRA(NSFont, self)->_isScreenFont ? NS_EXTRA(NSFont, self)->_renderingMode
                                                  : NSFontAntialiasedRenderingMode;
}

- (NSCharacterSet *) coveredCharacterSet {
    return O2FontGetCoveredCharacterSet((O2FontRef)NS_EXTRA(NSFont, self)->_cgFont);
}

- (NSStringEncoding) mostCompatibleStringEncoding {
    return NS_EXTRA(NSFont, self)->_encoding;
}

- (NSString *) familyName {
    // The UI variant of Apple Color Emoji is in no list of families.
    if (O2FontIsEmojiStandIn((O2FontRef) NS_EXTRA(NSFont, self)->_cgFont))
        return [(NSString *) O2FontCopyFamilyName((O2FontRef) NS_EXTRA(NSFont, self)->_cgFont) autorelease];
    NSString *familyName =
            [[NSFontFamily fontFamilyWithTypefaceName: _name] name];
    if (familyName == nil) {
        NSString *blank = @" ";
        NSMutableArray *nameComponents = [NSMutableArray
                arrayWithArray: [_name componentsSeparatedByString: blank]];
        while ([nameComponents count] > 1 && familyName == nil) {
            [nameComponents removeLastObject];
            familyName = [[NSFontFamily
                    installedFontFamilyWithName:
                            [nameComponents componentsJoinedByString: blank]]
                    name];
        }
    }

    // Fall back to using the font name - nil is not an option
    if (familyName == nil) {
        familyName = _name;
    }
    return familyName;
}

- (NSString *) displayName {
    if (O2FontIsEmojiStandIn((O2FontRef) NS_EXTRA(NSFont, self)->_cgFont))
        return [(NSString *) CGFontCopyFullName(NS_EXTRA(NSFont, self)->_cgFont) autorelease];
    NSFontTypeface *typeFace = [NSFontFamily fontTypefaceWithName: _name];
    // A name no family lists (the system font is "San Francisco") has no typeface; nil is not an option for callers.
    return [typeFace displayName] ?: _name;
}

- (NSDictionary *) _fontTraitsAsDictionary {
    NSMutableDictionary *traitsDictionary =
            [NSMutableDictionary dictionaryWithCapacity: 4];
    // Both symbolic (NSFontSymbolicTraits / CTFontSymbolicTraits, not
    // NSFontTraitMask) and weight (-1 to 1, not NSFontManager's 0 to 15) come
    // from CoreText.
    CTFontRef coreTextFont = [self _coreTextFont];
    NSDictionary *coreTextTraits = coreTextFont != NULL
            ? [(NSDictionary *) CTFontCopyTraits(coreTextFont) autorelease]
            : nil;
    NSNumber *symbolic =
            [coreTextTraits objectForKey: (NSString *) kCTFontSymbolicTrait];
    [traitsDictionary
            setObject: symbolic ? symbolic : [NSNumber numberWithUnsignedInt: 0]
               forKey: NSFontSymbolicTrait];
    NSNumber *weight = [coreTextTraits objectForKey: (NSString *) kCTFontWeightTrait];
    [traitsDictionary setObject: weight ? weight : [NSNumber numberWithDouble: 0]
                         forKey: NSFontWeightTrait];
    NSNumber *width =
            [coreTextTraits objectForKey: (NSString *) kCTFontWidthTrait];
    [traitsDictionary setObject: width ? width : [NSNumber numberWithDouble: 0]
                         forKey: NSFontWidthTrait];
    NSNumber *slant =
            [coreTextTraits objectForKey: (NSString *) kCTFontSlantTrait];
    [traitsDictionary setObject: slant ? slant : [NSNumber numberWithDouble: 0]
                         forKey: NSFontSlantTrait];
    return traitsDictionary;
}

- (NSFontDescriptor *) fontDescriptor {

    NSFontFamily *fontFamily =
            [NSFontFamily fontFamilyForFontName: [self fontName]];
    NSFontTypeface *typeface = [fontFamily typefaceWithName: [self fontName]];
    NSString *faceName = [typeface traitName];

    NSMutableDictionary *attributes = [NSMutableDictionary
            dictionaryWithObjectsAndKeys:
                    [self fontName], NSFontNameAttribute, [self familyName],
                    NSFontFamilyAttribute,
                    [NSNumber numberWithDouble: [self pointSize]],
                    NSFontSizeAttribute,
                    [self _fontTraitsAsDictionary], NSFontTraitsAttribute,
                    [NSNumber
                            numberWithDouble: [self maximumAdvancement].width],
                    NSFontFixedAdvanceAttribute, [self displayName],
                    NSFontVisibleNameAttribute, nil];
    if (faceName != nil)
        [attributes setObject: faceName forKey: NSFontFaceAttribute];

    NSFontDescriptor *descriptor =
            [NSFontDescriptor fontDescriptorWithFontAttributes: attributes];
    return descriptor;
}

- (NSFont *) printerFont {
    // Quartz fonts have no separate printer variant.
    return self;
}

// Whether the font lays out with whole-pixel advances. The system font never does: on macOS 10.14.4 and 27.3 its
// screen font has the advances of the font, also in a program that uses screen fonts.
static BOOL fontUsesIntegerAdvancements(NSFont *font) {
    return NS_EXTRA(NSFont, font)->_isScreenFont &&
           (NS_EXTRA(NSFont, font)->_renderingMode & NSFontIntegerAdvancementsRenderingMode) != 0 &&
           ![font _isSystemStandIn];
}

// QUIRK: -screenFont always has whole-pixel advances (antialiased integer advancements), at every point
// size, while -screenFontWithRenderingMode: with the default mode stops rounding above 16 pt.
// Evidence and test as for NSFontDefaultScreenIntegerAdvancementsLimit (the quirk_ checks of appkit-screen-font-metrics).
- (NSFont *) screenFont {
    return [self screenFontWithRenderingMode: NSFontAntialiasedIntegerAdvancementsRenderingMode];
}

// The largest point size for which NSFontDefaultRenderingMode asks for a
// screen font with whole-pixel advances.
//
// QUIRK: the default screen font rounds the glyph advances to whole pixels up
// to 16 pt and keeps the exact advances above that; NSFontIntegerAdvancements-
// RenderingMode (without antialiasing) rounds differently from the
// antialiased variant at some sizes, and is treated like it here.
// Evidence: black-box measurements of -[NSFont screenFontWithRenderingMode:]
// and -renderingMode on macOS 10.14.4 (tier 2), sizes 9 to 20 in 0.5 pt steps,
// Helvetica, Times-Roman, Courier and DejaVu Sans.
// Test: appkit-screen-font-metrics
static const CGFloat NSFontDefaultScreenIntegerAdvancementsLimit = 16;

- (NSFont *) screenFontWithRenderingMode: (NSFontRenderingMode) mode {
    if (mode == NSFontDefaultRenderingMode)
        mode = _pointSize <= NSFontDefaultScreenIntegerAdvancementsLimit
                ? NSFontAntialiasedIntegerAdvancementsRenderingMode
                : NSFontAntialiasedRenderingMode;
    else if (mode < NSFontAntialiasedRenderingMode || mode > NSFontAntialiasedIntegerAdvancementsRenderingMode)
        return nil;

    if (NS_EXTRA(NSFont, self)->_isScreenFont && NS_EXTRA(NSFont, self)->_renderingMode == mode)
        return self;

    NSFont *result;
    @synchronized(self) {
        result = NS_EXTRA(NSFont, self)->_screenFonts[mode];
        if (result == nil) {
            // Not entered in the font cache: -fontWithName:size: keeps returning the ordinary font.
            result = [[[self class] alloc] init];
            result->_name = [_name copy];
            result->_pointSize = _pointSize;
            memcpy(NS_EXTRA(NSFont, result)->_matrix, NS_EXTRA(NSFont, self)->_matrix,
                   sizeof(NS_EXTRA(NSFont, self)->_matrix));
            NS_EXTRA(NSFont, result)->_encoding = NS_EXTRA(NSFont, self)->_encoding;
            NS_EXTRA(NSFont, result)->_cgFont = CGFontRetain(NS_EXTRA(NSFont, self)->_cgFont);
            NS_EXTRA(NSFont, result)->_ctFont = (CTFontRef) [(id) NS_EXTRA(NSFont, self)->_ctFont retain];
            NS_EXTRA(NSFont, result)->_isScreenFont = YES;
            NS_EXTRA(NSFont, result)->_isVertical = NS_EXTRA(NSFont, self)->_isVertical;
            NS_EXTRA(NSFont, result)->_renderingMode = mode;
            NS_EXTRA(NSFont, self)->_screenFonts[mode] = result;
        }
    }
    return result;
}

// Font substitution for text, as AppKit offers it to browser engines (not declared in the SDK headers):
// the font that shows the text in place of `font`, which is `font` itself when it covers the text, or nil
// when no font does. The language argument is not used. Behaviour from black-box observation on macOS
// 26.7.3 and 10.14.4; test: tests/appkit-font-find-font-like.m.
+ (NSFont *) findFontLike: (NSFont *) font
                forString: (NSString *) string
                withRange: (NSRange) range
               inLanguage: (id) language
{
    if (font == nil || string == nil || range.location > [string length] ||
        range.length > [string length] - range.location || range.length == 0)
        return nil;

    CTFontRef base = (CTFontRef) font; // toll-free bridged
    CTFontRef substitute = CTFontCreateForString(base, (CFStringRef) string,
                                                 CFRangeMake(range.location, range.length));
    if (substitute == NULL)
        return nil;

    // CoreText answers with a font even where none has the characters. A font
    // needs no glyph for a variation selector (text or emoji style).
    NSString *wanted = [string substringWithRange: range];
    unichar *characters = malloc(range.length * sizeof(*characters));
    CGGlyph *glyphs = malloc(range.length * sizeof(*glyphs));
    bool covered = false;
    if (characters != NULL && glyphs != NULL) {
        [wanted getCharacters: characters];
        NSUInteger count = 1;
        for (NSUInteger i = 1; i < range.length; i++)
            if (characters[i] != 0xFE0E && characters[i] != 0xFE0F)
                characters[count++] = characters[i];
        covered = CTFontGetGlyphsForCharacters(substitute, characters, glyphs, count);
    }
    free(characters);
    free(glyphs);
    if (!covered) {
        CFRelease(substitute);
        return nil;
    }

    NSFont *result = nil;
    if (substitute == base || CFEqual(substitute, base)) {
        result = font;
    } else {
        CGFloat size = [font pointSize];
        NSString *name = (NSString *) CTFontCopyPostScriptName(substitute);
        result = (name != nil) ? [NSFont fontWithName: name size: size] : nil;
        [name release];
        if (result == nil) {
            name = (NSString *) CTFontCopyFullName(substitute);
            result = (name != nil) ? [NSFont fontWithName: name size: size] : nil;
            [name release];
        }
    }
    CFRelease(substitute);
    return result;
}

+ (NSFont *) findFontLike: (NSFont *) font
             forCharacter: (unichar) character
               inLanguage: (id) language
{
    NSString *string = [NSString stringWithCharacters: &character length: 1];
    return [self findFontLike: font forString: string
                    withRange: NSMakeRange(0, 1) inLanguage: language];
}

// The CTFont behind this font, for CoreText functions given an NSFont.
- (CTFontRef) _coreTextFont {
    return NS_EXTRA(NSFont, self)->_ctFont;
}

- (NSRect) boundingRectForFont {
    return CTFontGetBoundingBox(NS_EXTRA(NSFont, self)->_ctFont);
}

- (NSRect) boundingRectForGlyph: (NSGlyph) glyph {
    return [self boundingRectForCGGlyph: (CGGlyph) glyph];
}

- (NSRect) boundingRectForCGGlyph: (CGGlyph) glyph {
    NSRect rect = NSZeroRect;
    [self getBoundingRects: &rect forCGGlyphs: &glyph count: 1];
    return rect;
}

- (BOOL) isVertical {
    return NS_EXTRA(NSFont, self)->_isVertical;
}

// The font itself when it has no metrics for vertical text, as on macOS 10.14.4 and 27.3.
- (NSFont *) verticalFont {
    if ([self isVertical])
        return self;
    CTFontRef font = NS_EXTRA(NSFont, self)->_ctFont;
    CFDataRef metrics = CTFontCopyTable(font, kCTFontTableVmtx, kCTFontTableOptionNoOptions);
    if (metrics == NULL)
        return self;
    CFRelease(metrics);
    CTFontRef vertical = CTFontCreateCopyWithSymbolicTraits(font, 0, NULL,
                                                          kCTFontVerticalTrait, kCTFontVerticalTrait);
    if (vertical == NULL)
        return self;
    NSFont *result = [NSFont _fontWithCoreTextFont: vertical];
    CFRelease(vertical);
    return result;
}

- (NSMultibyteGlyphPacking) glyphPacking {
    return NSNativeShortGlyphPacking;
}

- (NSUInteger) numberOfGlyphs {
    return CTFontGetGlyphCount(NS_EXTRA(NSFont, self)->_ctFont);
}

- (NSGlyph) glyphWithName: (NSString *) name {
    return CTFontGetGlyphWithName(NS_EXTRA(NSFont, self)->_ctFont, (CFStringRef) name);
}

- (BOOL) glyphIsEncoded: (NSGlyph) glyph {
    return (glyph < CTFontGetGlyphCount(NS_EXTRA(NSFont, self)->_ctFont)) ? YES : NO;
}

- (NSSize) advancementForGlyph: (NSGlyph) glyph {
    return [self advancementForCGGlyph: (CGGlyph) glyph];
}

- (NSSize) advancementForCGGlyph: (CGGlyph) glyph {
    NSSize advance = NSZeroSize;
    [self getAdvancements: &advance forCGGlyphs: &glyph count: 1];
    return advance;
}

- (NSSize) maximumAdvancement {
    CGSize max = CGSizeZero;
    NSInteger glyph, glyphCount = CTFontGetGlyphCount(NS_EXTRA(NSFont, self)->_ctFont);
    CGGlyph glyphs[glyphCount];
    CGSize advances[glyphCount];

    for (glyph = 0; glyph < glyphCount; glyph++)
        glyphs[glyph] = glyph;

    CTFontGetAdvancesForGlyphs(NS_EXTRA(NSFont, self)->_ctFont, 0, glyphs, advances, glyphCount);

    BOOL integerAdvancements = fontUsesIntegerAdvancements(self);
    for (glyph = 0; glyph < glyphCount; glyph++) {
        if (integerAdvancements)
            advances[glyph].width = floor(advances[glyph].width + 0.5);
        max.width = MAX(max.width, advances[glyph].width);
        max.height = MAX(max.height, advances[glyph].height);
    }

    return max;
}

- (CGFloat) underlinePosition {
    return CTFontGetUnderlinePosition(NS_EXTRA(NSFont, self)->_ctFont);
}

- (CGFloat) underlineThickness {
    return CTFontGetUnderlineThickness(NS_EXTRA(NSFont, self)->_ctFont);
}

- (CGFloat) ascender {
    return CTFontGetAscent(NS_EXTRA(NSFont, self)->_ctFont);
}

// CT & NS descender value have opposite value on Cocoa
- (CGFloat) descender {
    return -CTFontGetDescent(NS_EXTRA(NSFont, self)->_ctFont);
}

- (CGFloat) leading {
    return CTFontGetLeading(NS_EXTRA(NSFont, self)->_ctFont);
}

// The line height is the sum of the individually rounded ascent, descent and
// leading, not the rounded sum.
//
// QUIRK: the rounding is applied per component; for DejaVu Sans at 11.5 pt
// (ascent 10.675, descent 2.712, no leading) the height is 14, not 13.
// Evidence: black-box measurement of -[NSLayoutManager defaultLineHeightForFont:]
// on macOS 10.14.4 (tier 2) for all 23 sizes from 9 to 20 pt in 0.5 pt steps of
// DejaVu Sans (no line gap); the screen font gives the same height. Fonts with
// a line gap (Helvetica, Times-Roman and Courier on that system) have larger
// heights than their reported ascent, descent and leading add up to; that is
// not covered here.
// Test: appkit-screen-font-metrics
- (CGFloat) defaultLineHeightForFont {
    CTFontRef font = NS_EXTRA(NSFont, self)->_ctFont;
    return floor(CTFontGetAscent(font) + 0.5) + floor(CTFontGetDescent(font) + 0.5) + floor(CTFontGetLeading(font) + 0.5);
}

- (BOOL) _isSystemStandIn {
    CGFontRef graphicsFont = CTFontCopyGraphicsFont(NS_EXTRA(NSFont, self)->_ctFont, NULL);
    BOOL system = O2FontUsesSystemLineMetrics((O2FontRef) graphicsFont);
    CGFontRelease(graphicsFont);
    return system;
}

// The height of one line of the system font where a string is measured or drawn as a whole (NSStringDrawing, cell
// sizes, UILabel), or 0 for any other font. NSLayoutManager keeps -defaultLineHeightForFont.
//
// QUIRK: up to 21 points the descent is rounded up, above that to the nearest point, like the ascent. So one line of
// the system font is 14 points high at 11 points, where -defaultLineHeightForFont: is 13. Not documented. Evidence:
// black-box observation of -[NSString sizeWithAttributes:], boundingRect, -[NSTextFieldCell cellSize] and UILabel on
// macOS 26.7.3 and 27.3, 4 to 50 points in 0.25 point steps (tier 2). On macOS 10.14.4 the same was seen up to 16 points, and
// rounding to the nearest point from 16.25; the two differ at 16.25 to 16.5 and 19 to 21 points. It was seen with the
// system font only: Times and Menlo round to the nearest point at every size.
// Test: appkit-system-font-line-metrics.m (test_quirk_string_line_height)
- (CGFloat) _systemStringLineHeight {
    if (![self _isSystemStandIn])
        return 0;
    CTFontRef font = NS_EXTRA(NSFont, self)->_ctFont;
    CGFloat descent = CTFontGetDescent(font);
    return floor(CTFontGetAscent(font) + 0.5) +
            ([self pointSize] <= 21 ? ceil(descent) : floor(descent + 0.5));
}

// Not declared by AppKit's headers; OpenSwiftUI sends it to fonts, CoreText's included. The line height without the leading.
// -defaultLineHeightForFont does not use it: an application's category may replace it with one that asks a layout manager.
// Evidence: black-box observation on macOS 26.7.3 (tier 2) of five fonts at five sizes.
// Test: tests/appkit-font-line-height.m
- (CGFloat) lineHeight {
    CTFontRef font = NS_EXTRA(NSFont, self)->_ctFont;
    return floor(CTFontGetAscent(font) + 0.5) + floor(CTFontGetDescent(font) + 0.5);
}

- (BOOL) isFixedPitch {
    // A font that declares itself fixed-pitch is, even if it has glyphs,
    // such as combining marks, with other advances.
    if (CTFontGetSymbolicTraits(NS_EXTRA(NSFont, self)->_ctFont) & kCTFontTraitMonoSpace)
        return YES;

    CGSize current;
    NSInteger glyph, glyphCount = CTFontGetGlyphCount(NS_EXTRA(NSFont, self)->_ctFont);
    CGGlyph glyphs[glyphCount];
    CGSize advances[glyphCount];

    for (glyph = 0; glyph < glyphCount; glyph++)
        glyphs[glyph] = glyph;

    CTFontGetAdvancesForGlyphs(NS_EXTRA(NSFont, self)->_ctFont, 0, glyphs, advances, glyphCount);
    current = advances[0];

    for (glyph = 1; glyph < glyphCount; glyph++) {
        if (advances[glyph].width != current.width ||
            advances[glyph].height != current.height)
            return NO;
    }

    return YES;
}

- (CGFloat) italicAngle {
    return CTFontGetSlantAngle(NS_EXTRA(NSFont, self)->_ctFont);
}

- (CGFloat) xHeight {
    return CTFontGetXHeight(NS_EXTRA(NSFont, self)->_ctFont);
}

- (CGFloat) capHeight {
    return CTFontGetCapHeight(NS_EXTRA(NSFont, self)->_ctFont);
}

- (void) setInContext: (NSGraphicsContext *) context {
    CGContextRef cgContext = [context graphicsPort];

    CGContextSetFont(cgContext, NS_EXTRA(NSFont, self)->_cgFont);
    CGContextSetFontSize(cgContext, _pointSize);

    CGAffineTransform textMatrix;

    // FIX, should check the focusView in the context instead of NSView's
    if ([[NSGraphicsContext currentContext] isFlipped])
        textMatrix = (CGAffineTransform){1, 0, 0, -1, 0, 0};
    else
        textMatrix = CGAffineTransformIdentity;

    CGContextSetTextMatrix(cgContext, textMatrix);
}

- (void) set {
    [self setInContext: [NSGraphicsContext currentContext]];
}

- (NSPoint) positionOfGlyph: (NSGlyph) current
            precededByGlyph: (NSGlyph) previous
                  isNominal: (BOOL *) isNominalp
{
    if (fontUsesIntegerAdvancements(self)) {
        // Whole-pixel advances of a screen font are not kerned.
        *isNominalp = YES;
        if (current == 0)
            return NSZeroPoint;
        return NSMakePoint([self advancementForGlyph: current].width, 0);
    }
    return [NS_EXTRA(NSFont, self)->_ctFont positionOfGlyph: current
                    precededByGlyph: previous
                          isNominal: isNominalp];
}

- (void) getAdvancements: (NSSize *) advancements
               forGlyphs: (const NSGlyph *) glyphs
                   count: (NSUInteger) count
{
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

- (void) getAdvancements: (NSSize *) advancements
              forCGGlyphs: (const CGGlyph *) glyphs
                    count: (NSUInteger) count {
    if (count == 0 || advancements == NULL || glyphs == NULL)
        return;
    CTFontGetAdvancesForGlyphs(NS_EXTRA(NSFont, self)->_ctFont,
                              [self isVertical] ? kCTFontOrientationVertical : kCTFontOrientationHorizontal,
                              glyphs, advancements, count);
    if (fontUsesIntegerAdvancements(self))
        for (NSUInteger i = 0; i < count; i++)
            advancements[i].width = floor(advancements[i].width + 0.5);
}

- (void) getAdvancements: (NSSize *) advancements
         forPackedGlyphs: (const void *) packed
                  length: (NSUInteger) length {
    [self getAdvancements: advancements forCGGlyphs: packed count: length];
}

- (void) getBoundingRects: (NSRect *) rects
                forGlyphs: (const NSGlyph *) glyphs
                    count: (NSUInteger) count {
    if (rects == NULL || glyphs == NULL)
        return;
    CGGlyph converted[128];
    while (count != 0) {
        NSUInteger length = MIN(count, sizeof(converted) / sizeof(*converted));
        for (NSUInteger i = 0; i < length; i++)
            converted[i] = (CGGlyph) glyphs[i];
        [self getBoundingRects: rects forCGGlyphs: converted count: length];
        count -= length;
        glyphs += length;
        rects += length;
    }
}

- (void) getBoundingRects: (NSRect *) rects
              forCGGlyphs: (const CGGlyph *) glyphs
                    count: (NSUInteger) count {
    if (count == 0 || rects == NULL || glyphs == NULL)
        return;
    CTFontGetBoundingRectsForGlyphs(NS_EXTRA(NSFont, self)->_ctFont,
                                   [self isVertical] ? kCTFontOrientationVertical : kCTFontOrientationHorizontal,
                                   glyphs, rects, count);
}

- (NSUInteger) getGlyphs: (NSGlyph *) glyphs
           forCharacters: (unichar *) characters
                  length: (NSUInteger) length
{
    CGGlyph cgGlyphs[length];
    NSInteger i;

    CTFontGetGlyphsForCharacters(NS_EXTRA(NSFont, self)->_ctFont, characters, cgGlyphs, length);

    for (i = 0; i < length; i++) {
        unichar check = characters[i];

        if (check < ' ' || (check >= 0x7F && check <= 0x9F) ||
            check == 0x2028 || check == 0x2029 || KTIsDefaultIgnorableCharacter(check))
            glyphs[i] = NSControlGlyph;
        else
            glyphs[i] = cgGlyphs[i];
    }

    return length;
}

// Private AppKit method that apps call: the glyph the font maps a
// character to, or 0 (.notdef) when it has none.
- (NSGlyph) _defaultGlyphForChar: (unichar) character {
    CGGlyph glyph = 0;
    CTFontGetGlyphsForCharacters(NS_EXTRA(NSFont, self)->_ctFont, &character, &glyph, 1);
    return glyph;
}

- (NSString *) description {
    return [NSString
            stringWithFormat: @"<%@ %@ %f>", [self class], _name, _pointSize];
}

- (id) _metaType {
    NSUnimplementedMethod();
    return nil;
}

@end

// CTFontRef and NSFont are toll-free bridged, so a font made with a CoreText
// function may be used as an NSFont. CoreText's font object answers NSFont's
// metric and glyph messages itself; it sends every other NSFont message to an
// NSFont that draws with the very same CTFont, so the font keeps the
// descriptor (features, variations) it was made with.
@implementation NSFont (CoreTextFonts)

+ (NSFont *) _fontWithCoreTextFont: (CTFontRef) ctFont
                              name: (NSString *) name
                          encoding: (NSStringEncoding) encoding
{
    CGFontRef cgFont = CTFontCopyGraphicsFont(ctFont, NULL);
    if (cgFont == NULL)
        return nil;
    // Not entered in the font cache, like the screen fonts.
    NSFont *font = [[self alloc] init];
    font->_name = (name != nil) ? [name copy] : (NSString *) CTFontCopyPostScriptName(ctFont);
    font->_pointSize = CTFontGetSize(ctFont);
    NS_EXTRA(NSFont, font)->_matrix[0] = font->_pointSize;
    NS_EXTRA(NSFont, font)->_matrix[3] = font->_pointSize;
    NS_EXTRA(NSFont, font)->_encoding = encoding;
    NS_EXTRA(NSFont, font)->_isVertical = (CTFontGetSymbolicTraits(ctFont) & kCTFontVerticalTrait) != 0;
    NS_EXTRA(NSFont, font)->_cgFont = cgFont;
    NS_EXTRA(NSFont, font)->_ctFont = (CTFontRef) [(id) ctFont retain];
    return [font autorelease];
}

+ (NSFont *) _fontWithCoreTextFont: (CTFontRef) ctFont {
    return [self _fontWithCoreTextFont: ctFont name: nil encoding: NSUnicodeStringEncoding];
}

@end

@implementation KTFont (NSFontMessages)

// The NSFont of a CTFont that stands where an NSFont belongs. Text layout (UIFoundation) asks for it, as it asks a
// UIFont: the CTFont answers some NSFont messages itself, with CoreText values (a positive descender, itself as its
// printer font), and laying out with it loses the advances of the NSFont.
// Test: appkit-ctfont-layout
- (id) _wrappedFont {
    return [NSFont _fontWithCoreTextFont: (CTFontRef) self];
}

- (id) forwardingTargetForSelector: (SEL) selector {
    if ([NSFont instancesRespondToSelector: selector]) {
        NSFont *font = [NSFont _fontWithCoreTextFont: (CTFontRef) self];
        if (font != nil)
            return font;
    }
    return [super forwardingTargetForSelector: selector];
}

- (BOOL) respondsToSelector: (SEL) selector {
    return [super respondsToSelector: selector] ||
           [NSFont instancesRespondToSelector: selector];
}

@end

#ifndef DARLING
@implementation NSFont (PortatibilityAdditions)

+ (void) setNibFontTranslator: (NSNibFontNameTranslator *) fontTranslator {
    [fontTranslator retain];
    [_nibFontTranslator release];
    _nibFontTranslator = fontTranslator;
}

+ (NSNibFontNameTranslator *) nibFontTranslator {
    return _nibFontTranslator;
}

@end
#endif

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSFontSystemDesignDefault = @"NSCTFontUIFontDesignDefault";
NSString *const NSFontSystemDesignTrait = @"NSCTFontUIFontDesignTrait";
