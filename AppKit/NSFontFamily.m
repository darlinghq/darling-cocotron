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

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSFontFamily.h>
#import <AppKit/NSFontTypeface.h>
#import <AppKit/NSGraphicsContext.h>
#import <CoreText/CoreText.h>
#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Font_freetype.h>

@interface NSFontFamily ()
+ (NSMutableArray *) fontFamilies;
+ (void) buildFontFamilies;
+ (NSArray *) _familyAndStyleForFontName: (NSString *) name;
+ (NSFontFamily *) _familyListingTypefaceName: (NSString *) name;
+ (void) _typefacesChanged;
- (NSFontTypeface *) _typefaceWithExactName: (NSString *) name;
@end

// The font system is asked through CoreText: listing fonts needs no window
// server.

// The family that the font system uses for a font or family name, or nil.
static NSString *substituteFamilyName(NSString *name) {
    CTFontRef font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
    NSString *family = nil;
    if (font != NULL) {
        family = [(NSString *) CTFontCopyFamilyName(font) autorelease];
        CFRelease(font);
    }
    return family;
}

static NSInteger compareDistances(id a, id b, void *context) {
    return [[a objectForKey: @"distance"] compare: [b objectForKey: @"distance"]];
}

static NSArray *typefacesFromDescriptors(NSArray *descriptors) {
    NSMutableArray *faces = [NSMutableArray array];
    for (id descriptor in descriptors) {
        NSString *name = [(NSString *) CTFontDescriptorCopyAttribute(
                (CTFontDescriptorRef) descriptor, kCTFontNameAttribute) autorelease];
        NSString *style = [(NSString *) CTFontDescriptorCopyAttribute(
                (CTFontDescriptorRef) descriptor, kCTFontStyleNameAttribute) autorelease];
        NSDictionary *traitsDictionary = [(NSDictionary *) CTFontDescriptorCopyAttribute(
                (CTFontDescriptorRef) descriptor, kCTFontTraitsAttribute) autorelease];
        NSNumber *weightNumber = [traitsDictionary objectForKey: (NSString *) kCTFontWeightTrait];
        NSNumber *symbolicNumber = [traitsDictionary objectForKey: (NSString *) kCTFontSymbolicTrait];
        uint32_t symbolic = [symbolicNumber unsignedIntValue];
        if (name == nil)
            continue;

        NSFontTraitMask traits =
                [NSFontFamily _traitsForCoreTextSymbolicTraits: symbolic];

        // Faces nearest to regular (or bold) weight and normal width come first, then
        // regular, italic, bold, bold italic: -typefaceWithTraits: takes the first face
        // with a trait mask.
        BOOL bold = (symbolic & kCTFontTraitBold) != 0;
        double weight = [weightNumber doubleValue];
        long distance = (long) (fabs(weight - (bold ? 0.4 : 0.0)) * 1000) * 1000;
        if (symbolic & (kCTFontTraitCondensed | kCTFontTraitExpanded))
            distance += 13;
        distance = distance * 4 + bold * 2 + ((symbolic & kCTFontTraitItalic) ? 1 : 0);

        NSFontTypeface *face = [[NSFontTypeface alloc]
                initWithName: name
                   traitName: style != nil ? style : @"Regular"
                      traits: traits];
        [faces addObject: [NSDictionary dictionaryWithObjectsAndKeys:
                face, @"face", [NSNumber numberWithLong: distance], @"distance", nil]];
        [face release];
    }
    [faces sortUsingFunction: compareDistances context: NULL];
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *entry in faces)
        [result addObject: [entry objectForKey: @"face"]];
    return result;
}

static NSArray *typefacesOfInstalledFamily(NSString *family) {
    NSDictionary *attributes = [NSDictionary dictionaryWithObject: family
            forKey: (NSString *) kCTFontFamilyNameAttribute];
    CTFontDescriptorRef query =
            CTFontDescriptorCreateWithAttributes((CFDictionaryRef) attributes);
    NSArray *descriptors = [(NSArray *) CTFontDescriptorCreateMatchingFontDescriptors(
            query, NULL) autorelease];
    CFRelease(query);
    return typefacesFromDescriptors(descriptors);
}

// The typefaces of a family. A name that is no installed family is answered
// by the family the font system substitutes for it.
static NSArray *typefacesForFamilyName(NSString *name) {
    NSArray *faces = typefacesOfInstalledFamily(name);
    if ([faces count] > 0)
        return faces;
    NSString *substitute = substituteFamilyName(name);
    if (substitute == nil)
        return [NSArray array];
    return typefacesOfInstalledFamily(substitute);
}

@implementation NSFontFamily

static NSMutableArray *sharedList = nil;
static NSMutableDictionary *sharedByName = nil;
// Each typeface name and the first family of sharedList that lists it. Built
// when first needed, and dropped when a family or a typeface is added.
static NSMutableDictionary *familyByTypefaceName = nil;
// What +_familyAndStyleForFontName: has answered for each name.
static NSMutableDictionary *resolvedNames = nil;
// The registry generation that the lists and name caches were filled at.
static NSUInteger listedGeneration = 0;

+ (NSMutableArray *) fontFamilies {
    @synchronized([NSFontFamily class]) {
        // Read before building, so that a change during the build is seen by the next call.
        NSUInteger generation = O2FontRegistryGeneration();

        if (sharedList == nil || generation != listedGeneration) {
            listedGeneration = generation;
            [sharedList release];
            [sharedByName release];
            [self _typefacesChanged];
            [resolvedNames removeAllObjects];
            sharedList = [NSMutableArray new];
            sharedByName = [NSMutableDictionary new];
            [self buildFontFamilies];
        }

        // Retained for the caller: a change of the fonts releases the list.
        return [[sharedList retain] autorelease];
    }
}

+ (NSFontTraitMask) _traitsForCoreTextSymbolicTraits: (uint32_t) symbolic {
    NSFontTraitMask traits = 0;
    if (symbolic & kCTFontTraitItalic)
        traits |= NSItalicFontMask;
    if (symbolic & kCTFontTraitBold)
        traits |= NSBoldFontMask;
    if (symbolic & kCTFontTraitCondensed)
        traits |= NSNarrowFontMask;
    if (symbolic & kCTFontTraitExpanded)
        traits |= NSExpandedFontMask;
    if (symbolic & kCTFontTraitMonoSpace)
        traits |= NSFixedPitchFontMask;
    return traits;
}

+ (NSFontTraitMask) _traitsOfFont: (NSFont *) font typeface: (NSFontTypeface *) typeface {
    if (typeface != nil)
        return [typeface traits];
    if (font == nil)
        return 0;

    return [self _traitsForCoreTextSymbolicTraits: CTFontGetSymbolicTraits((CTFontRef) font)];
}

+ (NSArray *) allFontFamilyNames {
    NSMutableArray *result = [NSMutableArray array];
    NSArray *families = [self fontFamilies];
    int i, count = [families count];

    // A family whose name starts with a period, such as the system font's, is not listed.
    for (i = 0; i < count; i++)
        if (![[[families objectAtIndex: i] name] hasPrefix: @"."])
            [result addObject: [[families objectAtIndex: i] name]];

    [result sortUsingSelector: @selector(compare:)];

    return result;
}

+ (void) addFontFamily: (NSFontFamily *) family {
    if (family == nil)
        return;
    @synchronized([NSFontFamily class]) {
        // Not +fontFamilies: it is building the list here, and a change meanwhile would start a second build.
        [sharedList addObject: family];
        NSString *name = [family name];
        if (name != nil)
            [sharedByName setObject: family forKey: name];
        [self _typefacesChanged];
    }
}

+ (void) _typefacesChanged {
    @synchronized([NSFontFamily class]) {
        [familyByTypefaceName release];
        familyByTypefaceName = nil;
    }
}

// The first family of +fontFamilies that lists a typeface of this name, or nil.
// Looking through every family for each name made drawing with a font no family
// lists, such as the system font, slower the more fonts are installed: every
// change of its traits looked up its name.
+ (NSFontFamily *) _familyListingTypefaceName: (NSString *) name {
    @synchronized([NSFontFamily class]) {
        if (familyByTypefaceName == nil) {
            NSArray *families = [[[self fontFamilies] copy] autorelease];
            NSMutableDictionary *index = [NSMutableDictionary new];

            for (NSFontFamily *family in families) {
                for (NSFontTypeface *typeface in [[[family typefaces] copy] autorelease]) {
                    NSString *typefaceName = [typeface name];

                    if (typefaceName != nil && [index objectForKey: typefaceName] == nil)
                        [index setObject: family forKey: typefaceName];
                }
            }
            familyByTypefaceName = index;
        }
        return [[[familyByTypefaceName objectForKey: name] retain] autorelease];
    }
}

+ (NSFontFamily *) addFontFamilyWithName: (NSString *) familyName {
    if (familyName == nil)
        return nil;
    // The typefaces are looked up when they are first needed (see
    // -_ensureTypefacesLoaded): asking the font system about every installed
    // family up front takes seconds on a system with many fonts.
    NSFontFamily *family = [[self alloc] initWithName: familyName];
    [self addFontFamily: family];
    return [family autorelease];
}

+ (void) buildFontFamilies {
    NSArray *initialFamilyNames =
            [(NSArray *) CTFontManagerCopyAvailableFontFamilyNames() autorelease];
    for (NSString *familyName in initialFamilyNames) {
        [self addFontFamilyWithName: familyName]->_installed = YES;
    }
    // The system font's family is in no list of names, but its faces are converted into each other like any other
    // family's.
    NSArray *systemFaces = O2FontCopyInstalledFaces(@".AppleSystemUIFont", nil, nil, nil);
    if ([systemFaces count] > 0)
        [self addFontFamilyWithName: @".AppleSystemUIFont"]->_installed = YES;
    [systemFaces release];
}

+ (NSFontFamily *) fontFamilyWithName: (NSString *) name {
    if (name == nil)
        return nil;
    @synchronized([NSFontFamily class]) {
        [self fontFamilies]; // Ensure buildFontFamilies has run
        NSFontFamily *family = [sharedByName objectForKey: name];
        if (family != nil)
            return [[family retain] autorelease];

        // Pretend to have this family.
        return [self addFontFamilyWithName: name];
    }
}

// A font can be named by something other than one of the typeface names
// listed for its family, such as a display name or a name that the font
// system substitutes. Ask the font system which face the name resolves to,
// and return that face's family and style names, or nil.
+ (NSArray *) _familyAndStyleForFontName: (NSString *) name {
    NSArray *result;
    NSUInteger generation;

    if (name == nil)
        return nil;

    @synchronized(self) {
        [self fontFamilies]; // Forgets the answers if the fonts changed
        generation = listedGeneration;
        if (resolvedNames == nil)
            resolvedNames = [NSMutableDictionary new];
        result = [[[resolvedNames objectForKey: name] retain] autorelease];
    }

    if (result == nil) {
        CTFontRef font = CTFontCreateWithName((CFStringRef) name, 12, NULL);
        NSString *family = nil, *style = nil;

        if (font != NULL) {
            family = (NSString *) CTFontCopyFamilyName(font);
            style = (NSString *) CTFontCopyName(font, kCTFontStyleNameKey);
            CFRelease(font);
        }

        if (family != nil && style != nil)
            result = [NSArray arrayWithObjects: family, style, nil];
        else
            result = (NSArray *) [NSNull null];
        [family release];
        [style release];

        @synchronized(self) {
            if (generation == O2FontRegistryGeneration())
                [resolvedNames setObject: result forKey: name];
        }
    }

    return (result == (NSArray *) [NSNull null]) ? nil : result;
}

+ (NSFontFamily *) installedFontFamilyWithName: (NSString *) name {
    if (name == nil)
        return nil;
    @synchronized([NSFontFamily class]) {
        [self fontFamilies];
        NSFontFamily *family = [sharedByName objectForKey: name];
        return family != nil && family->_installed
                ? [[family retain] autorelease]
                : nil;
    }
}

+ (NSFontFamily *) fontFamilyWithTypefaceName: (NSString *) name {
    if (name == nil)
        return nil;

    name = O2FontFaceNameOfName(name);

    NSArray *familyAndStyle = [self _familyAndStyleForFontName: name];

    // The family the font system resolves the name to is almost always the
    // answer; looking there first avoids loading the typefaces of every
    // family just to find a name.
    if (familyAndStyle != nil) {
        NSFontFamily *resolvedFamily;

        @synchronized([NSFontFamily class]) {
            [self fontFamilies];
            resolvedFamily = [[[sharedByName objectForKey:
                    [familyAndStyle objectAtIndex: 0]] retain] autorelease];
        }
        if ([resolvedFamily _typefaceWithExactName: name] != nil)
            return resolvedFamily;
    }

    NSFontFamily *listing = [self _familyListingTypefaceName: name];

    if (listing != nil)
        return listing;

    if (familyAndStyle == nil)
        return nil;

    NSFontFamily *family =
            [self installedFontFamilyWithName: [familyAndStyle objectAtIndex: 0]];

    if ([family typefaceWithName: name] == nil)
        return nil;

    return family;
}

+ (NSFontFamily *) fontFamilyForFontName: (NSString *) name {
    NSFontFamily *family = [self fontFamilyWithTypefaceName: name];
    if (family != nil)
        return family;
    return [self installedFontFamilyWithName: substituteFamilyName(name)];
}

+ (NSFontTypeface *) fontTypefaceWithName: (NSString *) name {
    return [[self fontFamilyWithTypefaceName: name] typefaceWithName: name];
}

- initWithName: (NSString *) name {
    _name = [name copy];
    _typefaces = [NSMutableArray new];
    _typefacesLoaded = NO;
    return self;
}

- (void) dealloc {
    [_name release];
    [_typefaces release];
    [super dealloc];
}

- (NSString *) name {
    return _name;
}

// Asks the font system for the family's typefaces the first time they are
// needed.
- (void) _ensureTypefacesLoaded {
    if (!_typefacesLoaded) {
        @synchronized(self) {
            if (!_typefacesLoaded) {
                NSArray *typefaces = typefacesForFamilyName(_name);
                if (typefaces != nil)
                    [_typefaces addObjectsFromArray: typefaces];
                _typefacesLoaded = YES;
            }
        }
    }
}

- (NSFontTypeface *) _typefaceWithExactName: (NSString *) name {
    [self _ensureTypefacesLoaded];
    int i, count = [_typefaces count];

    for (i = 0; i < count; i++) {
        NSFontTypeface *typeface = [_typefaces objectAtIndex: i];

        if ([[typeface name] isEqualToString: name])
            return typeface;
    }

    return nil;
}

- (NSFontTypeface *) typefaceWithName: (NSString *) name {
    name = O2FontFaceNameOfName(name);
    NSFontTypeface *typeface = [self _typefaceWithExactName: name];

    if (typeface != nil)
        return typeface;

    // Otherwise, take the face the name resolves to, if it is in this family.
    NSArray *familyAndStyle = [[self class] _familyAndStyleForFontName: name];

    if (![[familyAndStyle objectAtIndex: 0] isEqualToString: _name])
        return nil;

    NSString *style = [familyAndStyle objectAtIndex: 1];
    [self _ensureTypefacesLoaded];
    int i, count = [_typefaces count];

    for (i = 0; i < count; i++) {
        typeface = [_typefaces objectAtIndex: i];

        if ([[typeface traitName] isEqualToString: style])
            return typeface;
    }

    return nil;
}

- (NSFontTypeface *) typefaceWithTraits: (NSFontTraitMask) traits {
    [self _ensureTypefacesLoaded];
    int i, count = [_typefaces count];

    for (i = 0; i < count; i++) {
        NSFontTypeface *typeface = [_typefaces objectAtIndex: i];

        if ([typeface traits] == traits)
            return typeface;
    }

    return nil;
}

- (void) addTypeface: (NSFontTypeface *) typeface {
    if (typeface != nil) {
        // Typefaces added by the caller go after the ones the font system
        // lists, as when those were looked up when the family was created.
        [self _ensureTypefacesLoaded];
        [_typefaces addObject: typeface];
        [NSFontFamily _typefacesChanged];
    }
}

- (void) addTypefaces: (NSArray *) typefaces {
    if (typefaces != nil) {
        [self _ensureTypefacesLoaded];
        [_typefaces addObjectsFromArray: typefaces];
        [NSFontFamily _typefacesChanged];
    }
}

- (NSArray *) typefaces {
    [self _ensureTypefacesLoaded];
    return _typefaces;
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %p %@ %@>", [self class], self,
                                       _name, _typefaces];
}
@end
