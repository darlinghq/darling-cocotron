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

#import <objc/runtime.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontCollection.h>
#import <AppKit/NSFontDescriptor.h>
#import <AppKit/NSFontFamily.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSFontPanel.h>
#import <AppKit/NSFontTypeface.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSNibLoading.h>
#import <AppKit/NSRaise.h>
#import <AppKit/UIFontUnwrap.h>
#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Font_freetype.h>
#import <AppKit/AKThreadShared.h>
#import <AppKit/NSPrivateConstants.h>

// The name of another face of a font's family: the system font stays the system font.
static NSString *faceNameFor(NSFont *font, NSString *faceName) {
    return O2FontIsSystemName([font fontName]) ? O2FontSystemNameForFace(faceName) : faceName;
}

@implementation NSFontManager

static Class _fontManagerFactory;
static Class _fontPanelFactory;

+ (NSFontManager *) sharedFontManager {
    NSString *name = @"NSFontManager";

    if (_fontManagerFactory != Nil)
        name = NSStringFromClass(_fontManagerFactory);

    return AKThreadSharedInstance(name);
}

+ (void) setFontManagerFactory: (Class) value {
    _fontManagerFactory = value;
}

+ (void) setFontPanelFactory: (Class) value {
    _fontPanelFactory = value;
}

- init {
    _panel = nil;
    _action = @selector(changeFont:);
    _selectedFont = [[NSFont userFontOfSize: 0] retain];
    _isMultiple = NO;
    return self;
}

- delegate {
    return _delegate;
}

- target {
    return _target;
}

- (SEL) action {
    return _action;
}

- (void) setDelegate: delegate {
    _delegate = delegate;
}

- (void) setTarget: target {
    _target = target;
}

- (void) setAction: (SEL) value {
    _action = value;
}

- (NSFontAction) currentFontAction {
    return _currentFontAction;
}

- (void) removeFontDescriptor: (NSFontDescriptor *) descriptor fromCollection: (NSString *) name {
    if (descriptor == nil || name == nil)
        return;
    NSFontCollectionVisibility visibility = NSFontCollectionVisibilityProcess;
    NSFontCollection *collection = [NSFontCollection fontCollectionWithName: name visibility: visibility];
    if (collection == nil) {
        visibility = NSFontCollectionVisibilityUser;
        collection = [NSFontCollection fontCollectionWithName: name visibility: visibility];
    }
    if (collection == nil)
        return;
    NSMutableFontCollection *updated = [[collection mutableCopy] autorelease];
    NSUInteger before = [[updated queryDescriptors] count];
    [updated removeQueryForDescriptors: [NSArray arrayWithObject: descriptor]];
    if ([[updated queryDescriptors] count] != before)
        [NSFontCollection showFontCollection: updated withName: name visibility: visibility error: NULL];
}

- (NSArray *) collectionNames {
    return [NSFontCollection allFontCollectionNames];
}

- (BOOL) addCollection: (NSString *) name options: (int) options {
    NSFontCollectionVisibility visibility = (options & NSFontCollectionApplicationOnlyMask)
            ? NSFontCollectionVisibilityProcess : NSFontCollectionVisibilityUser;
    NSFontCollection *empty = [NSFontCollection fontCollectionWithDescriptors: [NSArray array]];
    return [NSFontCollection showFontCollection: empty withName: name visibility: visibility error: NULL];
}

- (void) addFontDescriptors: (NSArray *) descriptors toCollection: (NSString *) name {
    if ([descriptors count] == 0 || name == nil)
        return;
    NSFontCollectionVisibility visibility = NSFontCollectionVisibilityProcess;
    NSFontCollection *collection = [NSFontCollection fontCollectionWithName: name visibility: visibility];
    if (collection == nil) {
        visibility = NSFontCollectionVisibilityUser;
        collection = [NSFontCollection fontCollectionWithName: name visibility: visibility];
    }
    if (collection == nil)
        return;
    NSMutableFontCollection *updated = [[collection mutableCopy] autorelease];
    [updated addQueryForDescriptors: descriptors];
    [NSFontCollection showFontCollection: updated withName: name visibility: visibility error: NULL];
}

- (BOOL) removeCollection: (NSString *) name {
    NSFontCollectionVisibility visibility = NSFontCollectionVisibilityProcess | NSFontCollectionVisibilityUser;
    return [NSFontCollection hideFontCollectionWithName: name visibility: visibility error: NULL];
}

- (NSArray *) fontDescriptorsInCollection: (NSString *) name {
    return [[NSFontCollection fontCollectionWithName: name] queryDescriptors];
}

- (NSArray *) availableFonts {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *families = [NSFontFamily allFontFamilyNames];
    int i, count = [families count];

    for (i = 0; i < count; i++) {
        NSString *familyName = [families objectAtIndex: i];
        NSFontFamily *family =
                [NSFontFamily installedFontFamilyWithName: familyName];
        NSArray *typefaces = [family typefaces];
        int t, tcount = [typefaces count];

        for (t = 0; t < tcount; t++) {
            NSFontTypeface *typeface = [typefaces objectAtIndex: t];
            NSString *name = [typeface name];

            [result addObject: name];
        }
    }

    return result;
}

- (NSArray *) availableFontFamilies {
    NSArray *families = [NSFontFamily allFontFamilyNames];

    // The families every macOS provides are listed when an installed family stands in for them, as
    // -availableMembersOfFontFamily: answers for them. Code that looks a family up by scanning this
    // list (the common way, because NSFontManager wants exact names) must find them.
    NSArray *standIns = O2FontCopyStandardFamilyNamesWithStandIn();
    if ([standIns count] > 0) {
        NSMutableArray *merged = [NSMutableArray arrayWithArray: families];
        for (NSString *name in standIns) {
            if (![merged containsObject: name])
                [merged addObject: name];
        }
        families = [merged sortedArrayUsingSelector: @selector(localizedStandardCompare:)];
    }
    [standIns release];

    if (![_delegate respondsToSelector: @selector(fontManager:
                                                willIncludeFont:)])
        return families;
    else {
        NSMutableArray *result = [NSMutableArray array];
        int i, count = [families count];

        for (i = 0; i < count; i++) {
            NSString *familyName = [families objectAtIndex: i];
            for (NSArray *member in
                 [self availableMembersOfFontFamily: familyName]) {
                NSString *name = [member objectAtIndex: 0];

                if ([_delegate fontManager: self willIncludeFont: name]) {
                    [result addObject: familyName];
                    break;
                }
            }
        }

        return result;
    }
}

- (NSArray *) availableMembersOfFontFamily: (NSString *) familyName {
    NSMutableArray *result = [NSMutableArray array];
    if (familyName == nil)
        return result;
    // -fontFamilyWithName: pretends to have any family, which would list the
    // fallback font's faces for a name that is not installed.
    NSFontFamily *family =
            [NSFontFamily installedFontFamilyWithName: familyName];
    if (family == nil) {
        // The families every macOS provides (Times, Helvetica, ...) have members
        // when an installed family stands in for them.
        NSString *installed = O2FontCopyInstalledFamilyForStandardFamily(familyName);
        if (installed == nil)
            return result;
        familyName = [installed autorelease];
        family = [NSFontFamily installedFontFamilyWithName: familyName];
    }
    NSArray *typefaces = [family typefaces];
    int i, count = [typefaces count];

    for (i = 0; i < count; i++) {
        NSFontTypeface *typeface = [typefaces objectAtIndex: i];
        NSString *name = [typeface name];
        NSString *traitName = [typeface traitName];
        NSFontTraitMask traits = [typeface traits];
        // The weight scale runs from 0 to 15, 5 being the normal weight and 9
        // bold.
        int weight = (traits & NSBoldFontMask) ? 9 : 5;

        if (name == nil)
            name = familyName;
        if (traitName == nil)
            traitName = @"Regular";

        // Callers expect an array of four objects
        [result addObject: [NSArray arrayWithObjects: name, traitName,
                                                      [NSNumber
                                                              numberWithInt: weight],
                                                      [NSNumber
                                                              numberWithUnsignedInteger: traits],
                                                      nil]];
    }

    return result;
}

- (NSArray *) availableFontNamesMatchingFontDescriptor:
        (NSFontDescriptor *) descriptor
{
    if (descriptor == nil)
        return [NSArray array];

    NSArray *matches = [descriptor matchingFontDescriptorsWithMandatoryKeys: nil];
    NSMutableArray *names = [NSMutableArray arrayWithCapacity: [matches count]];
    NSMutableSet *seen = [NSMutableSet setWithCapacity: [matches count]];
    for (NSFontDescriptor *match in matches) {
        NSString *name = [match objectForKey: NSFontNameAttribute];
        if (name != nil && ![seen containsObject: name]) {
            [seen addObject: name];
            [names addObject: name];
        }
    }
    return names;
}

- (NSArray *) availableFontNamesWithTraits: (NSFontTraitMask) traits {
    NSMutableArray *result = [NSMutableArray array];

    // QUIRK: the answer is every face whose traits (as -availableMembersOfFontFamily: lists them)
    // contain all the bits of the mask, so NSItalicFontMask also lists bold italic faces, and a
    // mask of 0 (or one with NSUnitalicFontMask / NSUnboldFontMask, which no face reports) lists
    // nothing. The documentation says "exactly" the traits and says 0 means neither italic nor
    // bold; macOS does not do that. Evidence: black-box observation on macOS 10.14.4 (x86_64,
    // i386) and 26.7.3 (tier 2): masks 0, unitalic, unbold, unitalic|unbold, bold|unitalic give
    // an empty array; italic, bold, italic|bold, expanded, condensed and fixed pitch equal the
    // faces of the member table with those bits set. The order is unspecified (not sorted).
    // Test: appkit-nsfontmanager-font-names-with-traits (quirk_ lines).
    if (traits == 0)
        return result;

    for (NSString *familyName in [NSFontFamily allFontFamilyNames]) {
        NSFontFamily *family =
                [NSFontFamily installedFontFamilyWithName: familyName];

        for (NSFontTypeface *typeface in [family typefaces])
            if (([typeface traits] & traits) == traits)
                [result addObject: [typeface name]];
    }

    return result;
}

- (BOOL) fontNamed: (NSString *) name hasTraits: (NSFontTraitMask) traits {
    NSFont *font = [NSFont fontWithName: name size: 12];
    NSFontTraitMask fontTraits = [self traitsOfFont: font];
    return (traits & fontTraits) == traits;
}

- (NSFont *) fontWithFamily: (NSString *) familyName
                     traits: (NSFontTraitMask) traits
                     weight: (int) weight
                       size: (CGFloat) size
{
    // Note : weight is ignored
    if (familyName == nil)
        return nil;

    // -fontFamilyWithName: invents any unknown family into availableFontFamilies;
    // only resolve installed families or standard-family stand-ins.
    NSFontFamily *family = [NSFontFamily installedFontFamilyWithName: familyName];
    if (family == nil) {
        NSString *installed = O2FontCopyInstalledFamilyForStandardFamily(familyName);
        if (installed == nil)
            return nil;
        family = [NSFontFamily installedFontFamilyWithName: [installed autorelease]];
        if (family == nil)
            return nil;
    }

    NSArray *typefaces = [family typefaces];
    int i, count = [typefaces count];
    NSString *fontName = nil;

    for (i = 0; i < count; i++) {
        NSFontTypeface *typeface = [typefaces objectAtIndex: i];
        NSFontTraitMask checkTraits = [typeface traits];

        if (((traits & NSItalicFontMask) == (checkTraits & NSItalicFontMask)) &&
            ((traits & NSBoldFontMask) == (checkTraits & NSBoldFontMask))) {
            fontName = [typeface name];
            break;
        }
    }

    if (fontName == nil) {
        // match something!
        if ([typefaces count] > 0) {
            NSFontTypeface *typeface = [typefaces objectAtIndex: 0];
            fontName = [typeface name];
        }
    }

    NSFont *font = nil;
    if (fontName != nil) {
        font = [NSFont fontWithName: fontName size: size];
    } else {
        NSLog(@"unable to match any font in faces '%@' of family '%@' with "
              @"traits mask: %d",
              typefaces, familyName, traits);
    }

    return font;
}

- (int) weightOfFont: (NSFont *) font {
    return 5; // default to the normal weight
}

- (NSFontTraitMask) traitsOfFont: (NSFont *) font {
    NSFontTypeface *typeface =
            [NSFontFamily fontTypefaceWithName: [font fontName]];

    return [NSFontFamily _traitsOfFont: font typeface: typeface];
}

- (NSString *) localizedNameForFamily: (NSString *) family
                                 face: (NSString *) face
{
    if (face == nil) {
        return family;
    }
    return [NSString stringWithFormat: @"%@ %@", family, face];
}

- (void) setFontPanel: (NSFontPanel *) panel {
    panel = [panel retain];
    [_panel release];
    _panel = panel;
}

- (NSFontPanel *) fontPanel: (BOOL) create {
    if (_panel == nil && create) {
        [NSBundle loadNibNamed: @"NSFontPanel" owner: self];
    }

    if (![_panel setFrameUsingName: @"NSFontPanel"]) {
        [_panel center];
    }
    [_panel setFrameAutosaveName: @"NSFontPanel"];

    [_panel setPanelFont: _selectedFont isMultiple: _isMultiple];
    return _panel;
}

- (void) dealloc {
    [NS_EXTRA(NSFontManager, self)->_fontMenu release];
    NS_EXTRA_FREE(NSFontManager, self);
    [super dealloc];
}

- (void) setFontMenu: (NSMenu *) newMenu {
    newMenu = [newMenu retain];
    [NS_EXTRA(NSFontManager, self)->_fontMenu release];
    NS_EXTRA(NSFontManager, self)->_fontMenu = newMenu;
}

- (NSMenu *) fontMenu: (BOOL) create {
    // GUESS: the documentation says create == YES builds the menu when there is none; Darling
    // has no default Font menu, so this answers nil then, as it does for create == NO.
    return NS_EXTRA(NSFontManager, self)->_fontMenu;
}

- (BOOL) sendAction {
    return [NSApp sendAction: _action
                          to: _target
                        from: self];
}

// YES unless set otherwise (observed on macOS 26.7.3 and Mac OS X 10.14.4: the font manager starts enabled, and there is one font manager,
// so the flag of the shared one is the flag of every instance made with alloc/init). An associated object, not an instance variable: a
// subclass compiled against the macOS class keeps its ivar layout. Nothing else in Darling reads the flag; -validateMenuItem: answers the
// same whether it is set or not on both Macs (probed with and without a selected font).
static const char NSFontManagerEnabledKey;

- (BOOL) isEnabled {
    NSNumber *flag = objc_getAssociatedObject(self, &NSFontManagerEnabledKey);
    return flag == nil ? YES : [flag boolValue];
}

- (void) setEnabled: (BOOL) flag {
    objc_setAssociatedObject(self, &NSFontManagerEnabledKey, [NSNumber numberWithBool: flag],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL) isMultiple {
    return _isMultiple;
}

- (NSFont *) selectedFont {
    return _selectedFont;
}

- (void) _configureMenu: (NSMenu *) menu
                forFont: (NSFont *) font
             isMultiple: (BOOL) isMultiple {
    NSArray *items = [menu itemArray];
    int i, count = [items count];

    for (i = 0; i < count; i++) {
        NSMenuItem *item = [items objectAtIndex: i];

        if ([item hasSubmenu])
            [self _configureMenu: [item submenu]
                         forFont: font
                      isMultiple: isMultiple];
        else if (sel_isEqual([item action], @selector(addFontTrait:)) &&
                 [item target] == self) {
            unsigned tag = [item tag];
            // A mixed selection offers Bold/Italic rather than Unbold/Unitalic based on only the first run.
            NSFontTraitMask traits = isMultiple ? 0 : [self traitsOfFont: font];

            if (tag & (NSItalicFontMask | NSUnitalicFontMask)) {
                if (traits & NSItalicFontMask) {
                    [item setTag: NSUnitalicFontMask];
                    [item setTitle: NSLocalizedStringFromTableInBundle(
                                            @"Unitalic", nil,
                                            [NSBundle bundleForClass:
                                                              [NSFontManager
                                                                      class]],
                                            @"Remove the italic font trait")];
                } else {
                    [item setTag: NSItalicFontMask];
                    [item setTitle: NSLocalizedStringFromTableInBundle(
                                            @"Italic", nil,
                                            [NSBundle bundleForClass:
                                                              [NSFontManager
                                                                      class]],
                                            @"Add the italic font trait")];
                }
            }
            if (tag & (NSBoldFontMask | NSUnboldFontMask)) {
                if (traits & NSBoldFontMask) {
                    [item setTag: NSUnboldFontMask];
                    [item setTitle: NSLocalizedStringFromTableInBundle(
                                            @"Unbold", nil,
                                            [NSBundle bundleForClass:
                                                              [NSFontManager
                                                                      class]],
                                            @"Remove the bold font trait")];
                } else {
                    [item setTag: NSBoldFontMask];
                    [item setTitle: NSLocalizedStringFromTableInBundle(
                                            @"Bold", nil,
                                            [NSBundle bundleForClass:
                                                              [NSFontManager
                                                                      class]],
                                            @"Add the bold font trait")];
                }
            }
        }
    }
}

- (void) setSelectedFont: (NSFont *) font isMultiple: (BOOL) flag {
    [_selectedFont autorelease];
    _selectedFont = [font retain];
    _isMultiple = flag;

    [[self fontPanel: NO] setPanelFont: font isMultiple: flag];
    [self _configureMenu: [NSApp mainMenu] forFont: font isMultiple: flag];
}

- (void) setSelectedAttributes: (NSDictionary *) attributes isMultiple: (BOOL) flag {
    NSFont *font = _NSFontUnwrappingUIFont([attributes objectForKey: NSFontAttributeName]);
    if (font != nil)
        [self setSelectedFont: font isMultiple: flag];
}

- (void) _udpdateSelectedFont {
    if (_selectedFont) {
        NSFont *font = [self convertFont: _selectedFont];
        if (font && font != _selectedFont) {
            [self setSelectedFont: font isMultiple: _isMultiple];
        }
    }
}

- (NSFont *) convertFont: (NSFont *) font {

    if (font == nil) {
        return nil;
    }
    switch (_currentFontAction) {

    case NSNoFontChangeAction:
        break;

    case NSViaPanelFontAction:
        font = [_panel panelConvertFont: font];
        break;

    case NSAddTraitFontAction:
        font = [self convertFont: font toHaveTrait: _currentTrait];
        break;

    case NSSizeUpFontAction:
        font = [self convertFont: font toSize: [font pointSize] + 1];
        break;

    // QUIRK: Smaller takes one point off the size and does not stop at 1 point: a
    // result of 0 or less is passed on and asks for the default size, 12 points,
    // as +fontWithName:size: does, so a 1 point font becomes a 12 point one. The
    // documentation does not describe the smallest size. Evidence: black-box
    // observation on macOS 10.14.4 and 26.7.3 (tier 2), sizes 0.1 to 13.
    // Test: tests/appkit-fontmanager-size-down.m
    case NSSizeDownFontAction:
        font = [self convertFont: font toSize: [font pointSize] - 1];
        break;

    case NSHeavierFontAction:
        font = [self convertWeight: YES ofFont: font];
        break;

    case NSLighterFontAction:
        font = [self convertWeight: NO ofFont: font];
        break;

    case NSRemoveTraitFontAction:
        font = [self convertFont: font toNotHaveTrait: _currentTrait];
        break;
    }

    return font;
}

- (NSFont *) convertFont: (NSFont *) font toSize: (CGFloat) size {
    if (size == [font pointSize])
        return font;

    return [NSFont fontWithName: [font fontName] size: size];
}

- (BOOL) _canConvertFont: (NSFont *) font
             toHaveTrait: (NSFontTraitMask) addTraits
{
    NSFontFamily *family =
            [NSFontFamily fontFamilyForFontName: [font fontName]];
    NSFontTypeface *typeface = [family typefaceWithName: [font fontName]];
    NSFontTraitMask traits = [NSFontFamily _traitsOfFont: font typeface: typeface];

    if (addTraits & NSItalicFontMask) {
        traits |= NSItalicFontMask;
    }

    if (addTraits & NSBoldFontMask) {
        traits |= NSBoldFontMask;
    }

    if (addTraits & NSUnboldFontMask) {
        traits &= ~NSBoldFontMask;
    }

    if (addTraits & NSUnitalicFontMask) {
        traits &= ~NSItalicFontMask;
    }

    NSFontTypeface *newface = [family typefaceWithTraits: traits];
    return newface != nil;
}

- (NSFont *) convertFont: (NSFont *) font
             toHaveTrait: (NSFontTraitMask) addTraits
{
    if (font == nil) {
        return nil;
    }

    NSFontFamily *family =
            [NSFontFamily fontFamilyForFontName: [font fontName]];
    NSFontTypeface *typeface = [family typefaceWithName: [font fontName]];
    NSFontTraitMask traits = [NSFontFamily _traitsOfFont: font typeface: typeface];
    NSFontTraitMask originalTraits = traits;
    NSFontTypeface *newface;

    if (addTraits & NSItalicFontMask)
        traits |= NSItalicFontMask;
    if (addTraits & NSBoldFontMask)
        traits |= NSBoldFontMask;
    if (addTraits & NSUnboldFontMask)
        traits &= ~NSBoldFontMask;
    if (addTraits & NSUnitalicFontMask)
        traits &= ~NSItalicFontMask;

    // A font that already has the requested traits is returned as it is: the
    // face found for the trait mask can be another face of the family, with a
    // different name.
    if (traits == originalTraits)
        return font;

    newface = [family typefaceWithTraits: traits];

    if (newface != nil) {
        return [NSFont fontWithName: faceNameFor(font, [newface name]) size: [font pointSize]];
    }
    NSLog(@"%s failed, %@ %d", sel_getName(_cmd), [font fontName], addTraits);
    return font;
}

- (NSFont *) convertFont: (NSFont *) font
          toNotHaveTrait: (NSFontTraitMask) trait
{
    if (font == nil) {
        return nil;
    }

    // Look up by font name so unlisted fonts do not invent a bogus family.
    NSFontFamily *family = [NSFontFamily fontFamilyForFontName: [font fontName]];
    NSFontTypeface *typeface = [family typefaceWithName: [font fontName]];
    NSFontTraitMask traits = [NSFontFamily _traitsOfFont: font typeface: typeface];
    if ((traits & trait) == 0)
        return font; // it has none of these traits already
    traits &= ~trait; // remove the traits
    NSFontTypeface *newface;

    newface = [family typefaceWithTraits: traits];

    if (newface != nil) {
        return [NSFont fontWithName: faceNameFor(font, [newface name]) size: [font pointSize]];
    }
    NSLog(@"%s failed, %@ %d", sel_getName(_cmd), [font fontName], trait);
    return font;
}

- (NSFont *) convertFont: (NSFont *) font toFace: (NSString *) typeface {
    if (font == nil) {
        return nil;
    }

    NSFont *convertedFont = [NSFont fontWithName: typeface
                                            size: [font pointSize]];
    if (convertedFont) {
        return convertedFont;
    }

    // Return the original font if the conversion fails - same as Apple
    return font;
}

- (NSFont *) convertFont: (NSFont *) font toFamily: (NSString *) family {
    if (font == nil) {
        return nil;
    }

    // Look up by font name so unlisted fonts do not invent a bogus family.
    NSFontFamily *fontFamily =
            [NSFontFamily fontFamilyForFontName: [font fontName]];
    NSFontTypeface *typeface = [fontFamily typefaceWithName: [font fontName]];
    NSFontTraitMask traits = [NSFontFamily _traitsOfFont: font typeface: typeface];
    NSFont *converted = [self fontWithFamily: family
                                      traits: traits
                                      weight: 5
                                        size: [font pointSize]];
    return converted != nil ? converted : font;
}

- (NSFont *) convertWeight: (BOOL) heavierNotLighter ofFont: (NSFont *) font {
    if (font == nil) {
        return nil;
    }

    NSLog(@"convertWeight: %d ofFont: %@ ignored", heavierNotLighter, font);
    return font;
}

- (NSFontTraitMask) convertFontTraits: (NSFontTraitMask) traits {
    if (_currentFontAction == NSAddTraitFontAction) {
        traits |= _currentTrait & ~(NSUnboldFontMask | NSUnitalicFontMask);
        if (_currentTrait & NSUnboldFontMask)
            traits &= ~NSBoldFontMask;
        if (_currentTrait & NSUnitalicFontMask)
            traits &= ~NSItalicFontMask;
    } else if (_currentFontAction == NSRemoveTraitFontAction) {
        traits &= ~_currentTrait;
    }
    return traits;
}

- (NSDictionary *) convertAttributes: (NSDictionary *) attributes {
    if (attributes == nil)
        return nil;

    NSMutableDictionary *result = [[attributes mutableCopy] autorelease];
    id fontObj = [result objectForKey: NSFontAttributeName];
    NSFont *font = _NSFontUnwrappingUIFont(fontObj);
    if ([font isKindOfClass: [NSFont class]]) {
        NSFont *converted = [self convertFont: font];
        if (converted != nil && converted != font)
            [result setObject: converted forKey: NSFontAttributeName];
    }
    return result;
}

- (void) addFontTrait: sender {
    _currentTrait = [sender tag];
    _currentFontAction = NSAddTraitFontAction;

    [self sendAction];

    [self _udpdateSelectedFont];
}

- (void) modifyFont: sender {
    _currentFontAction = [sender tag];

    [self sendAction];

    [self _udpdateSelectedFont];
}

- (void) modifyFontViaPanel: sender {
    _currentFontAction = NSViaPanelFontAction;

    [self sendAction];

    [self _udpdateSelectedFont];
}

- (void) removeFontTrait: sender {
    _currentTrait = [sender tag];
    _currentFontAction = NSRemoveTraitFontAction;

    [self sendAction];

    [self _udpdateSelectedFont];
}

- (void) orderFrontFontPanel: sender {
    [[NSFontPanel sharedFontPanel] orderFront: sender];
}

- (void) orderFrontStylesPanel: sender {
    NSUnimplementedMethod();
}

#pragma mark -
#pragma mark Font Menu Support

- (BOOL) validateMenuItem: (NSMenuItem *) item {
    BOOL valid = YES;
    SEL action = [item action];
    if (action == @selector(addFontTrait:)) {
        NSInteger tag = [item tag];
        valid = [self _canConvertFont: [self selectedFont] toHaveTrait: tag];
    }
    return valid;
}

@end

// Values observed on macOS 26.1 (black-box probe of the exported symbols).
NSString *const NSFontMenuName = @"NSFontMenu";
