/* Copyright (C) 2026 Lubos Dolezel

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

#import "private-include/AppKit/DarlingDisplay.h"
#import <AppKit/NSAppearance.h>
#import <AppKit/NSColor.h>
#import <CoreGraphics/CoreGraphicsPrivate.h>
#import <CoreFoundation/CFPreferences.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSGraphicsContext.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSFontTypeface.h>
#import <AppKit/NSPrintInfo.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSSavePanel.h>
#import <AppKit/NSOpenPanel.h>
#import <Onyx2D/O2Font_freetype.h>
#import <fontconfig/fontconfig.h>

@interface NSApplication (DarlingWindowIcon)
// See NSApplication.m: the image the window-system backends use for window icons.
- (NSImage *) _windowApplicationIconImage;
@end

void NSColorSetCatalogColor(NSColorListName catalogName, NSColorName colorName, NSColor *color);

// NSColor_dynamic.m
@interface NSColor_dynamic : NSColor
+ (NSColor *) _colorWithName: (NSColorName) name light: (NSColor *) light dark: (NSColor *) dark;
@end

// A colour that is dark under DarkAqua (or an appearance derived from it) and light otherwise.
static NSColor *dynamicMenuColor(NSColorName name, NSColor *light, NSColor *dark) {
    return [NSColor_dynamic _colorWithName: name light: light dark: dark];
}

@implementation DarlingDisplay

+ (BOOL) appKitPreference: (CFStringRef) key {
    Boolean valid = false;
    Boolean value = CFPreferencesGetAppBooleanValue(
            key, CFSTR("org.darlinghq.AppKit"), &valid);
    return valid && value;
}

- (id) init {
    if ((self = [super init]) != nil) {
        _buttonClickCounts = [NSMutableDictionary new];
        _controlActsAsCommand = [[self class] appKitPreference: CFSTR("ControlKeyActsAsCommand")];
    }
    return self;
}

// With ControlKeyActsAsCommand set, Control+C, V and X (without Command or
// Option; Shift is kept) are the copy, paste and cut shortcuts of macOS; every
// other Control chord is left alone.
- (BOOL) controlStandsInForCommand: (NSEventModifierFlags) flags
                       keyEquivalent: (unichar) key
{
    return _controlActsAsCommand && (flags & NSControlKeyMask) &&
           !(flags & (NSCommandKeyMask | NSAlternateKeyMask)) &&
           (key == 'c' || key == 'v' || key == 'x');
}

- (NSEvent *) applyControlActsAsCommandToKeyEvent: (NSEvent *) event {
    if (!_controlActsAsCommand || ([event type] != NSKeyDown && [event type] != NSKeyUp))
        return event;
    NSString *letters = [event charactersIgnoringModifiers];
    if ([letters length] != 1)
        return event;
    unichar key = [letters characterAtIndex: 0];
    unichar lower = (key >= 'A' && key <= 'Z') ? key + ('a' - 'A') : key;
    NSEventModifierFlags flags = [event modifierFlags];
    if (lower >= 0x100 || ![self controlStandsInForCommand: flags keyEquivalent: lower])
        return event;
    return [NSEvent keyEventWithType: [event type]
                            location: [event locationInWindow]
                       modifierFlags: (flags & ~NSControlKeyMask) | NSCommandKeyMask
                           timestamp: [event timestamp]
                        windowNumber: [event windowNumber]
                             context: nil
                          characters: letters
         charactersIgnoringModifiers: letters
                           isARepeat: [event isARepeat]
                             keyCode: [event keyCode]];
}

- (void) dealloc {
    [_buttonClickCounts release];
    [_applicationIconPixels release];
    [super dealloc];
}

- (NSData *) applicationIconPixelsOfSide: (int) side {
    if (side < 1 || side > 4096)
        return nil;
    NSNumber *key = [NSNumber numberWithInt: side];
    NSData *cached = [_applicationIconPixels objectForKey: key];
    if (cached != nil)
        return cached;
    NSImage *image = [NSApp _windowApplicationIconImage];
    if (image == nil || [image size].width <= 0 || [image size].height <= 0)
        return nil;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, side, side, 8, 0, colorSpace,
            kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(colorSpace);
    if (context == NULL)
        return nil;
    NSMutableData *pixels = [NSMutableData dataWithLength: (size_t) side * side * 4];
    [NSGraphicsContext saveGraphicsState];
    @try {
        [NSGraphicsContext setCurrentContext:
                [NSGraphicsContext graphicsContextWithGraphicsPort: context flipped: NO]];
        // The icon is square on macOS; a non-square image is fitted, not stretched.
        NSSize size = [image size];
        CGFloat scale = side / MAX(size.width, size.height);
        NSRect target = NSMakeRect((side - size.width * scale) / 2, (side - size.height * scale) / 2,
                                   size.width * scale, size.height * scale);
        [image drawInRect: target fromRect: NSZeroRect operation: NSCompositeCopy fraction: 1.0];
    } @finally {
        [NSGraphicsContext restoreGraphicsState];
    }
    const uint8_t *source = CGBitmapContextGetData(context);
    size_t sourceStride = CGBitmapContextGetBytesPerRow(context);
    for (int row = 0; row < side; row++)
        memcpy((uint8_t *) [pixels mutableBytes] + (size_t) row * side * 4, source + row * sourceStride,
               (size_t) side * 4);
    CGContextRelease(context);

    if (_applicationIconPixels == nil)
        _applicationIconPixels = [NSMutableDictionary new];
    [_applicationIconPixels setObject: pixels forKey: key];
    return pixels;
}

- (void) applicationIconImageChanged {
    [_applicationIconPixels removeAllObjects];
}

- (NSColor *) colorWithName: (NSString *) colorName {
    // The disabled text colour and the menu highlight are the values macOS 10.14 returns in the light
    // appearance, converted to sRGB. There is no public menu background or menu text colour to read back; the
    // menu text takes the label colour's value. The menu background and the menu bar colour are the sRGB values
    // of the pixels of window images of a menu and of the menu bar on 10.14.4 (black-box, tier 2; the original
    // is a translucent material, so these are what it shows over a light backdrop). Test: appkit-menu-look.m.
    // QUIRK: under DarkAqua the menu background is the opaque sRGB grey 55 and the menu item text is white at 84.7%
    // (the value of controlTextColor there). Evidence: window images of pop-up menus and colour values read on macOS
    // 10.14.4 with the application's appearance set to DarkAqua (tier 2, black-box).
    // Test: appkit-menu-dark.m
    if ([colorName isEqual: @"menuBackgroundColor"])
        return dynamicMenuColor(colorName, [NSColor colorWithSRGBRed: 246.0f / 255 green: 246.0f / 255 blue: 246.0f / 255 alpha: 1.0f],
                                [NSColor colorWithSRGBRed: 55.0f / 255 green: 55.0f / 255 blue: 55.0f / 255 alpha: 1.0f]);
    if ([colorName isEqual: @"mainMenuBarColor"])
        // QUIRK: the dark menu bar is the sRGB grey 34 on all its rows, without a line at its edge. Evidence: screen images
        // on macOS 10.14.4 in dark mode (tier 2, black-box). Test: appkit-menu-bar-dark.m
        return dynamicMenuColor(colorName, [NSColor colorWithSRGBRed: 251.0f / 255 green: 252.0f / 255 blue: 251.0f / 255 alpha: 1.0f],
                                [NSColor colorWithSRGBRed: 34.0f / 255 green: 34.0f / 255 blue: 34.0f / 255 alpha: 1.0f]);
    if ([colorName isEqual: @"controlShadowColor"])
        return [NSColor darkGrayColor];
    if ([colorName isEqual: @"controlLightHighlightColor"])
        return [NSColor lightGrayColor];
    // QUIRK: the header colours of macOS 10.14 (light appearance). Evidence: black-box reads of +headerColor and
    // +headerTextColor converted to sRGB on macOS 10.14.4 (tier 2): gray 0.667, and black at alpha 0.847.
    // Test: appkit-table-header-aqua.m (test_quirk_header_colors)
    if ([colorName isEqual: @"headerColor"])
        return [NSColor colorWithSRGBRed: 0.666667f green: 0.666667f blue: 0.666667f alpha: 1.0f];
    if ([colorName isEqual: @"selectedTextColor"])
        return [NSColor whiteColor];
    if ([colorName isEqual: @"menuItemTextColor"])
        return dynamicMenuColor(colorName, [NSColor colorWithSRGBRed: 0.0f green: 0.0f blue: 0.0f alpha: 0.847f],
                                [NSColor colorWithSRGBRed: 1.0f green: 1.0f blue: 1.0f alpha: 0.847f]);
    if ([colorName isEqual: @"selectedMenuItemTextColor"])
        return [NSColor whiteColor];
    if ([colorName isEqual: @"selectedMenuItemColor"])
        return [NSColor colorWithSRGBRed: 0.259f green: 0.467f blue: 0.957f alpha: 1.0f];
    if ([colorName isEqual: @"windowFrameColor"])
        return [NSColor lightGrayColor];
    if ([colorName isEqual: @"shadowColor"])
        return [NSColor colorWithGenericGamma22White: 0.0f alpha: 1.0f];
    if ([colorName isEqual: @"alternateSelectedControlTextColor"])
        return [NSColor colorWithGenericGamma22White: 1.0f alpha: 1.0f];
    if ([colorName isEqual: @"alternateSelectedControlColor"])
        return [NSColor colorWithSRGBRed: 0.0f
                                   green: 0.388235f
                                    blue: 0.882353f
                                    alpha: 1.0f];
    if ([colorName isEqual: @"controlDarkShadowColor"])
        return [NSColor colorWithCalibratedRed: 0.0f
                                         green: 0.0f
                                          blue: 0.0f
                                         alpha: 1.0f];
    if ([colorName isEqual: @"controlHighlightColor"])
        return [NSColor colorWithCalibratedRed: 0.890097f
                                         green: 0.890097f
                                          blue: 0.890097f
                                         alpha: 1.0f];
    if ([colorName isEqual: @"knobColor"])
        return [NSColor colorWithSRGBRed: 0.60f
                                   green: 0.60f
                                    blue: 0.733333f
                                    alpha: 1.0f];
    if ([colorName isEqual: @"scrollBarColor"])
        return [NSColor colorWithSRGBRed: 0.666667f
                                   green: 0.666667f
                                    blue: 0.666667f
                                    alpha: 1.0f];
    if ([colorName isEqual: @"secondarySelectedControlColor"])
        return [NSColor colorWithSRGBRed: 0.862745f
                                   green: 0.862745f
                                    blue: 0.862745f
                                    alpha: 1.0f];
    if ([colorName isEqual: @"selectedKnobColor"])
        return [NSColor colorWithSRGBRed: 0.40f
                                   green: 0.40f
                                    blue: 0.60f
                                    alpha: 1.0f];

    // The under page background, find highlight and system colors of the System catalog. The values are those
    // of macOS 10.14 in the light appearance, measured with black-box probes
    // (mac-probes/ua3-system-colors.m): later releases move some of them slightly.
    if ([colorName isEqual: @"underPageBackgroundColor"])
        return [NSColor colorWithSRGBRed: 0.588f green: 0.588f blue: 0.588f alpha: 0.898f];
    if ([colorName isEqual: @"findHighlightColor"])
        return [NSColor colorWithSRGBRed: 1.0f green: 1.0f blue: 0.0f alpha: 1.0f];
    if ([colorName isEqual: @"systemRedColor"])
        return [NSColor colorWithSRGBRed: 1.0f green: 0.231f blue: 0.188f alpha: 1.0f];
    if ([colorName isEqual: @"systemGreenColor"])
        return [NSColor colorWithSRGBRed: 0.157f green: 0.804f blue: 0.255f alpha: 1.0f];
    if ([colorName isEqual: @"systemBlueColor"])
        return [NSColor colorWithSRGBRed: 0.0f green: 0.478f blue: 1.0f alpha: 1.0f];
    if ([colorName isEqual: @"systemOrangeColor"])
        return [NSColor colorWithSRGBRed: 1.0f green: 0.584f blue: 0.0f alpha: 1.0f];
    if ([colorName isEqual: @"systemYellowColor"])
        return [NSColor colorWithSRGBRed: 1.0f green: 0.8f blue: 0.0f alpha: 1.0f];
    if ([colorName isEqual: @"systemBrownColor"])
        return [NSColor colorWithSRGBRed: 0.635f green: 0.518f blue: 0.369f alpha: 1.0f];
    if ([colorName isEqual: @"systemPinkColor"])
        return [NSColor colorWithSRGBRed: 1.0f green: 0.176f blue: 0.333f alpha: 1.0f];
    if ([colorName isEqual: @"systemPurpleColor"])
        return [NSColor colorWithSRGBRed: 0.686f green: 0.322f blue: 0.871f alpha: 1.0f];
    if ([colorName isEqual: @"systemGrayColor"])
        return [NSColor colorWithSRGBRed: 0.557f green: 0.557f blue: 0.576f alpha: 1.0f];

    // A name the catalog does not have has no color.
    return nil;
}

- (void) _addSystemColor: (NSColor *) result forName: (NSString *) colorName {
    NSColorSetCatalogColor(@"System", colorName, result);
}

- (NSTimeInterval) textCaretBlinkInterval {
    return 0.5;
}


- (NSSet *) allFontFamilyNames {
    FcPattern *pat = FcPatternCreate();
    // Avoid the variadic FcObjectSetBuild(): fontconfig is a native (Linux) library, and on
    // arm64 Darwin and Linux pass variadic arguments differently (stack vs. registers).
    FcObjectSet *props = FcObjectSetCreate();
    FcObjectSetAdd(props, FC_FAMILY);

    FcFontSet *set = O2FontListFonts(pat, props);
    NSMutableSet *ret = [NSMutableSet set];

    for (int i = 0; i < set->nfont; i++) {
        FcChar8 *family;
        if (FcPatternGetString(set->fonts[i], FC_FAMILY, 0, &family) ==
            FcResultMatch && family != NULL) {
            NSString *familyStr = [NSString stringWithCString: (const char *) family
                                                     encoding: NSUTF8StringEncoding];
            if (familyStr == nil)
                familyStr = [NSString stringWithCString: (const char *) family
                                               encoding: NSISOLatin1StringEncoding];
            if (familyStr != nil)
                [ret addObject: familyStr];
        }
    }

    FcPatternDestroy(pat);
    FcObjectSetDestroy(props);
    FcFontSetDestroy(set);
    return ret;
}

static NSString *matchedFamily(FcConfig *config, NSString *family) {
    FcPattern *pat = FcPatternCreate();
    if (family != nil) {
        FcPatternAddString(pat, FC_FAMILY,
                           (const FcChar8 *) [family UTF8String]);
    }
    FcConfigSubstitute(config, pat, FcMatchPattern);
    FcDefaultSubstitute(pat);

    FcResult result;
    FcPattern *match = O2FontMatchFont(pat, &result);
    FcPatternDestroy(pat);
    if (match == NULL)
        return nil;

    FcChar8 *matched = NULL;
    NSString *res = nil;
    if (FcPatternGetString(match, FC_FAMILY, 0, &matched) == FcResultMatch)
        res = [NSString stringWithUTF8String: (const char *) matched];
    FcPatternDestroy(match);
    return res;
}

- (NSString *) substituteFamilyName: (NSString *) familyName {
    return matchedFamily(O2FontSharedFontConfig(), familyName);
}

// A generic family with no installed member matches the same default font as
// a pattern without any family.
- (NSString *) fontFamilyNameForGenericFamily: (NSString *) generic {
    FcConfig *config = O2FontSharedFontConfig();
    NSString *family = matchedFamily(config, generic);
    if (family == nil || [family isEqualToString: matchedFamily(config, nil)])
        return nil;
    return family;
}

// NSUnboldFontMask and NSUnitalicFontMask are conversion requests, not face
// traits.
static NSFontTraitMask fontTraitsOfPattern(FcPattern *p) {
    int slant = FC_SLANT_ROMAN, width = FC_WIDTH_NORMAL,
        weight = FC_WEIGHT_REGULAR;
    FcPatternGetInteger(p, FC_SLANT, 0, &slant);
    FcPatternGetInteger(p, FC_WIDTH, 0, &width);
    FcPatternGetInteger(p, FC_WEIGHT, 0, &weight);

    NSFontTraitMask traits = 0;
    if (slant == FC_SLANT_OBLIQUE || slant == FC_SLANT_ITALIC)
        traits |= NSItalicFontMask;
    if (weight >= FC_WEIGHT_SEMIBOLD)
        traits |= NSBoldFontMask;
    if (width <= FC_WIDTH_SEMICONDENSED)
        traits |= NSNarrowFontMask;
    else if (width >= FC_WIDTH_SEMIEXPANDED)
        traits |= NSExpandedFontMask;
    return traits;
}

// -[NSFontFamily typefaceWithTraits:] takes the first face with a trait mask,
// so list the faces nearest to regular (or bold) weight and normal width first,
// then regular, italic, bold, bold italic.
static int fontPatternDistance(FcPattern *p) {
    int slant = FC_SLANT_ROMAN, width = FC_WIDTH_NORMAL,
        weight = FC_WEIGHT_REGULAR;
    FcPatternGetInteger(p, FC_SLANT, 0, &slant);
    FcPatternGetInteger(p, FC_WIDTH, 0, &width);
    FcPatternGetInteger(p, FC_WEIGHT, 0, &weight);
    BOOL bold = weight >= FC_WEIGHT_SEMIBOLD;
    int target = bold ? FC_WEIGHT_BOLD : FC_WEIGHT_REGULAR;
    return (abs(weight - target) * 1000 + abs(width - FC_WIDTH_NORMAL)) * 4 +
           bold * 2 + (slant != FC_SLANT_ROMAN);
}

static int compareFontPatterns(const void *a, const void *b) {
    return fontPatternDistance(*(FcPattern *const *) a) -
           fontPatternDistance(*(FcPattern *const *) b);
}

- (NSArray<NSFontTypeface *> *) fontTypefacesForFamilyName:
        (NSString *) familyName
{
    familyName = [self substituteFamilyName: familyName];
    if (familyName == nil) {
        return [NSArray array];
    }
    FcPattern *pat = FcPatternCreate();
    FcPatternAddString(pat, FC_FAMILY,
                       (unsigned char *) [familyName UTF8String]);
    // Not FcObjectSetBuild(): see -allFontFamilyNames.
    FcObjectSet *props = FcObjectSetCreate();
    FcObjectSetAdd(props, FC_FAMILY);
    FcObjectSetAdd(props, FC_STYLE);
    FcObjectSetAdd(props, FC_SLANT);
    FcObjectSetAdd(props, FC_WIDTH);
    FcObjectSetAdd(props, FC_WEIGHT);

    FcFontSet *set = O2FontListFonts(pat, props);
    NSMutableArray *ret = [NSMutableArray array];
    qsort(set->fonts, set->nfont, sizeof(FcPattern *), compareFontPatterns);

    for (int i = 0; i < set->nfont; i++) {
        FcChar8 *typeface;
        FcPattern *p = set->fonts[i];
        if (FcPatternGetString(p, FC_STYLE, 0, &typeface) == FcResultMatch && typeface != NULL) {
            NSString *traitName =
                    [NSString stringWithCString: (const char *) typeface
                                       encoding: NSUTF8StringEncoding];
            if (traitName == nil)
                traitName = [NSString stringWithCString: (const char *) typeface
                                               encoding: NSISOLatin1StringEncoding];
            if (traitName == nil)
                traitName = @"Regular";

            FcChar8 *pattern = FcNameUnparse(p);
            NSString *name = nil;
            if (pattern != NULL) {
                name = [NSString stringWithCString: (const char *) pattern
                                          encoding: NSUTF8StringEncoding];
                if (name == nil)
                    name = [NSString stringWithCString: (const char *) pattern
                                              encoding: NSISOLatin1StringEncoding];
                FcStrFree(pattern);
            }
            if (name == nil)
                name = traitName;

            NSFontTypeface *face = [[NSFontTypeface alloc]
                    initWithName: name
                       traitName: traitName
                          traits: fontTraitsOfPattern(p)];
            if (face != nil) {
                [ret addObject: face];
                [face release];
            }
        }
    }

    FcPatternDestroy(pat);
    FcObjectSetDestroy(props);
    FcFontSetDestroy(set);
    return ret;
}

- (CGFloat) scrollerWidth {
    return 15.0;
}

- (CGFloat) doubleClickInterval {
    return _CGSDoubleClickInterval();
}

- (int) runModalPageLayoutWithPrintInfo: (NSPrintInfo *) printInfo {
    NSUnimplementedMethod();
    return 0;
}

- (int) runModalPrintPanelWithPrintInfoDictionary:
        (NSMutableDictionary *) attributes
{
    NSUnimplementedMethod();
    return 0;
}

- (O2Context *) graphicsPortForPrintOperationWithView: (NSView *) view
                                            printInfo: (NSPrintInfo *) printInfo
                                            pageRange: (NSRange) pageRange
{
    NSUnimplementedMethod();
    return nil;
}

- (int) savePanel: (NSSavePanel *) savePanel
        runModalForDirectory: (NSString *) directory
                        file: (NSString *) file
{
    NSUnimplementedMethod();
    return 0;
}

- (int) openPanel: (NSOpenPanel *) openPanel
        runModalForDirectory: (NSString *) directory
                        file: (NSString *) file
                       types: (NSArray *) types
{
    NSUnimplementedMethod();
    return 0;
}

@end

#import <AppKit/NSGraphicsStyle.h>

@implementation NSGraphicsStyle (Overrides)
- (void) drawMenuBranchArrowInRect: (NSRect) rect selected: (BOOL) selected {
    NSImage *arrow = [NSImage imageNamed: @"NSMenuArrow"];
    // ??? magic numbers
    rect.origin.y += 5;
    rect.origin.x -= 2;
    [arrow drawInRect: rect
             fromRect: NSZeroRect
            operation: NSCompositeSourceOver
             fraction: 1.0];
}

@end

