/* Copyright (c) 2007 Christopher J. W. Lloyd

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

#import <AppKit/NSDisplay.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontDescriptor.h>
#import <AppKit/NSRaise.h>
#import <Foundation/NSAffineTransform.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>
#import <CoreText/CTFontDescriptor.h>
#import <CoreText/CTFontSPI.h>
#import <Onyx2D/O2Font.h>
#import <Onyx2D/O2Font_freetype.h>
#import <objc/runtime.h>
#import "KTFontDescriptor.h"

NSFontVariationAxisKey const NSFontVariationAxisIdentifierKey = @"NSCTVariationAxisIdentifier";
NSFontVariationAxisKey const NSFontVariationAxisMinimumValueKey = @"NSCTVariationAxisMinimumValue";
NSFontVariationAxisKey const NSFontVariationAxisMaximumValueKey = @"NSCTVariationAxisMaximumValue";
NSFontVariationAxisKey const NSFontVariationAxisDefaultValueKey = @"NSCTVariationAxisDefaultValue";
NSFontVariationAxisKey const NSFontVariationAxisNameKey = @"NSCTVariationAxisName";

NSFontDescriptorAttributeName NSFontFamilyAttribute = @"NSFontFamilyAttribute";
NSFontDescriptorAttributeName NSFontNameAttribute = @"NSFontNameAttribute";
NSFontDescriptorAttributeName NSFontFaceAttribute = @"NSFontFaceAttribute";
NSFontDescriptorAttributeName NSFontSizeAttribute = @"NSFontSizeAttribute";
NSFontDescriptorAttributeName NSFontVisibleNameAttribute = @"NSFontVisibleNameAttribute";
NSFontDescriptorAttributeName NSFontMatrixAttribute = @"NSFontMatrixAttribute";
NSFontDescriptorAttributeName NSFontVariationAttribute = @"NSCTFontVariationAttribute";
NSFontDescriptorAttributeName NSFontCharacterSetAttribute = @"NSCTFontCharacterSetAttribute";
NSFontDescriptorAttributeName NSFontCascadeListAttribute = @"NSCTFontCascadeListAttribute";
NSFontDescriptorAttributeName NSFontTraitsAttribute = @"NSCTFontTraitsAttribute";
NSFontDescriptorAttributeName NSFontFixedAdvanceAttribute = @"NSCTFontFixedAdvanceAttribute";
NSFontDescriptorAttributeName NSFontFeatureSettingsAttribute = @"NSCTFontFeatureSettingsAttribute";

NSFontDescriptorFeatureKey NSFontFeatureSelectorIdentifierKey = @"CTFeatureSelectorIdentifier";
NSFontDescriptorFeatureKey NSFontFeatureTypeIdentifierKey = @"CTFeatureTypeIdentifier";

NSFontDescriptorTraitKey NSFontSymbolicTrait = @"NSCTFontSymbolicTrait";
NSFontDescriptorTraitKey NSFontWeightTrait = @"NSCTFontWeightTrait";
NSFontDescriptorTraitKey NSFontWidthTrait = @"NSCTFontProportionTrait";
NSFontDescriptorTraitKey NSFontSlantTrait = @"NSCTFontSlantTrait";

// The weights are single-precision values widened to CGFloat.
const NSFontWeight NSFontWeightThin = -0.6f;
const NSFontWeight NSFontWeightLight = -0.4f;
const NSFontWeight NSFontWeightUltraLight = -0.8f;
const NSFontWeight NSFontWeightBlack = 0.62f;
const NSFontWeight NSFontWeightHeavy = 0.56f;
const NSFontWeight NSFontWeightSemibold = 0.3f;
const NSFontWeight NSFontWeightBold = 0.4f;
const NSFontWeight NSFontWeightMedium = 0.23f;
const NSFontWeight NSFontWeightRegular = 0;

// The widths too.
const NSFontWidth NSFontWidthCompressed = -0.3f;
const NSFontWidth NSFontWidthCondensed = -0.2f;
const NSFontWidth NSFontWidthStandard = 0;
const NSFontWidth NSFontWidthExpanded = 0.2f;

NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignDefault = @"NSCTFontUIFontDesignDefault";
NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignSerif = @"NSCTFontUIFontDesignSerif";
NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignMonospaced = @"NSCTFontUIFontDesignMonospaced";
NSFontDescriptorSystemDesign const NSFontDescriptorSystemDesignRounded = @"NSCTFontUIFontDesignRounded";

static NSString *const NSFontUIFontDesignTrait = @"NSCTFontUIFontDesignTrait";

@implementation NSFontDescriptor : NSObject

- initWithFontAttributes: (NSDictionary *) attributes {
    _attributes = [attributes copy];
    return self;
}

+ (BOOL) supportsSecureCoding {
    return YES;
}

- (instancetype) initWithCoder: (NSCoder *) coder {
    NSDictionary *attributes;
    if ([coder allowsKeyedCoding]) {
        NSSet *classes = [NSSet setWithObjects: [NSDictionary class], [NSArray class], [NSNumber class],
                          [NSString class], [NSData class], [NSURL class], [NSCharacterSet class],
                          [NSAffineTransform class], [NSFontDescriptor class], nil];
        attributes = [coder decodeObjectOfClasses: classes forKey: @"NSFontDescriptorAttributes"];
    } else {
        attributes = [coder decodeObject];
    }
    return [self initWithFontAttributes: attributes];
}

- (void) encodeWithCoder: (NSCoder *) coder {
    if ([coder allowsKeyedCoding])
        [coder encodeObject: _attributes forKey: @"NSFontDescriptorAttributes"];
    else
        [coder encodeObject: _attributes];
}

- (void) dealloc {
    [_attributes release];
    [super dealloc];
}

- copyWithZone: (NSZone *) zone {
    return [self retain];
}

- (NSString *) description {
    return [NSString stringWithFormat: @"<%@ %@>", [self class], _attributes];
}

+ fontDescriptorWithFontAttributes: (NSDictionary *) attributes {
    return [[[self allocWithZone: NULL] initWithFontAttributes: attributes]
            autorelease];
}

+ fontDescriptorWithName: (NSString *) name
                  matrix: (NSAffineTransform *) matrix
{
    // A nil name gives a descriptor without attributes, as on macOS 10.14.4
    // and 26.7.3 (test: tests/appkit-font-descriptor-size-number.m).
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    if (name != nil) {
        [attributes setObject: name forKey: NSFontNameAttribute];
        if (matrix != nil)
            [attributes setObject: matrix forKey: NSFontMatrixAttribute];
    }

    return [[[self allocWithZone: NULL] initWithFontAttributes: attributes]
            autorelease];
}

+ fontDescriptorWithName: (NSString *) name size: (CGFloat) pointSize {
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    if (name != nil) {
        [attributes setObject: name forKey: NSFontNameAttribute];
        [attributes setObject: [NSNumber numberWithDouble: pointSize]
                       forKey: NSFontSizeAttribute];
    }

    return [[[self allocWithZone: NULL] initWithFontAttributes: attributes]
            autorelease];
}

- (NSDictionary *) fontAttributes {
    return _attributes;
}

- objectForKey: (NSString *) attributeKey {
    return [_attributes objectForKey: attributeKey];
}

- (NSString *) postscriptName {
    return [self objectForKey: NSFontNameAttribute];
}

- (BOOL) requiresFontAssetRequest {
    return [[self objectForKey: (NSString *) kCTFontDownloadableAttribute] boolValue] &&
           ![[self objectForKey: (NSString *) kCTFontDownloadedAttribute] boolValue];
}

- (CGFloat) pointSize {
    return (CGFloat) [[_attributes objectForKey: NSFontSizeAttribute]
            doubleValue];
}

- (NSAffineTransform *) matrix {
    return [_attributes objectForKey: NSFontMatrixAttribute];
}

- (NSFontSymbolicTraits) symbolicTraits {
    NSDictionary *fontTraits =
            [_attributes objectForKey: NSFontTraitsAttribute];
    return [[fontTraits objectForKey: NSFontSymbolicTrait] unsignedIntValue];
}

- (NSFontDescriptor *) fontDescriptorByAddingAttributes:
        (NSDictionary *) attributes
{
    NSMutableDictionary *copy =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];

    [copy addEntriesFromDictionary: attributes];

    return [[self class] fontDescriptorWithFontAttributes: copy];
}

// A descriptor with another family no longer names the font it came from: observed on macOS 10.14.4 and 26.7.3,
// the result of -fontDescriptorWithFamily: has neither a font name nor a face; everything else is kept. (macOS also
// drops the name in -fontDescriptorWithFace:; here it stays, because CoreText resolves the face of a descriptor that
// has a name, while the descriptors of NSFont carry a regular weight trait that would win over the face.)
// Test: tests/appkit-font-descriptor-family-face.m
- (NSFontDescriptor *) fontDescriptorWithFace: (NSString *) face {
    NSMutableDictionary *copy =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];

    [copy setObject: face forKey: NSFontFaceAttribute];

    return [[self class] fontDescriptorWithFontAttributes: copy];
}

- (NSFontDescriptor *) fontDescriptorWithFamily: (NSString *) family {
    NSMutableDictionary *copy =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];

    [copy removeObjectForKey: NSFontNameAttribute];
    [copy removeObjectForKey: NSFontFaceAttribute];
    [copy setObject: family forKey: NSFontFamilyAttribute];

    return [[self class] fontDescriptorWithFontAttributes: copy];
}

- (NSFontDescriptor *) fontDescriptorWithMatrix: (NSAffineTransform *) matrix {
    NSMutableDictionary *copy =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];

    [copy setObject: matrix forKey: NSFontMatrixAttribute];

    return [[self class] fontDescriptorWithFontAttributes: copy];
}

- (NSFontDescriptor *) fontDescriptorWithSize: (CGFloat) pointSize {
    NSMutableDictionary *copy =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];

    [copy setObject: [NSNumber numberWithDouble: pointSize]
             forKey: NSFontSizeAttribute];

    return [[self class] fontDescriptorWithFontAttributes: copy];
}

- (NSFontDescriptor *) fontDescriptorWithSymbolicTraits:
        (NSFontSymbolicTraits) traits
{
    NSMutableDictionary *copy =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];

    NSMutableDictionary *traitsCopy = [NSMutableDictionary
            dictionaryWithDictionary:
                    [_attributes objectForKey: NSFontTraitsAttribute]];
    [traitsCopy setObject: [NSNumber numberWithUnsignedInt: traits]
                   forKey: NSFontSymbolicTrait];
    [copy setObject: traitsCopy forKey: NSFontTraitsAttribute];

    return [[self class] fontDescriptorWithFontAttributes: copy];
}

// Only system font descriptors and their design variants have designs;
// non-default designs map to fontconfig's CSS generic families.
- (NSFontDescriptor *) fontDescriptorWithDesign:
        (NSFontDescriptorSystemDesign) design
{
    NSString *systemFamily = [[NSFont systemFontOfSize: 0] familyName];
    if (systemFamily == nil) {
        return nil;
    }
    NSDictionary *traits = [_attributes objectForKey: NSFontTraitsAttribute];
    if ([traits objectForKey: NSFontUIFontDesignTrait] == nil) {
        NSFont *font = [NSFont fontWithDescriptor: self size: [self pointSize]];
        if (![[font familyName] isEqualToString: systemFamily]) {
            return nil;
        }
    }

    NSString *generic = nil;
    if ([design isEqualToString: NSFontDescriptorSystemDesignSerif]) {
        generic = @"serif";
    } else if ([design isEqualToString: NSFontDescriptorSystemDesignMonospaced]) {
        generic = @"monospace";
    } else if ([design isEqualToString: NSFontDescriptorSystemDesignRounded]) {
        generic = @"ui-rounded";
    } else if (![design isEqualToString: NSFontDescriptorSystemDesignDefault]) {
        return nil;
    }

    NSString *family = systemFamily;
    if (generic != nil) {
        // Programs do not expect nil here, as macOS has a font for each design (Keka puts it into text attributes).
        family = [[NSDisplay currentDisplay] fontFamilyNameForGenericFamily: generic] ?: systemFamily;
    }

    NSMutableDictionary *attributes =
            [NSMutableDictionary dictionaryWithDictionary: _attributes];
    [attributes removeObjectsForKeys: [NSArray arrayWithObjects:
        NSFontNameAttribute, NSFontVisibleNameAttribute, NSFontFaceAttribute,
        NSFontFixedAdvanceAttribute, nil
    ]];
    [attributes setObject: family forKey: NSFontFamilyAttribute];
    NSMutableDictionary *designTraits =
            [NSMutableDictionary dictionaryWithDictionary: traits];
    [designTraits setObject: design forKey: NSFontUIFontDesignTrait];
    [attributes setObject: designTraits forKey: NSFontTraitsAttribute];

    return [[self class] fontDescriptorWithFontAttributes: attributes];
}

// The names of the faces that CoreText finds for some of the attributes, or nil; only those with all the traits.
static NSArray *faceNames(NSDictionary *attributes, NSArray *keys, CTFontSymbolicTraits traits) {
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        id value = [attributes objectForKey: key];
        if (value != nil)
            [query setObject: value forKey: key];
    }
    CTFontDescriptorRef descriptor = CTFontDescriptorCreateWithAttributes((CFDictionaryRef) query);
    NSArray *faces = [(NSArray *) CTFontDescriptorCreateMatchingFontDescriptors(descriptor, NULL) autorelease];
    CFRelease(descriptor);

    NSMutableArray *names = [NSMutableArray array];
    for (id face in faces) {
        NSString *name = [(id) CTFontDescriptorCopyAttribute((CTFontDescriptorRef) face, kCTFontNameAttribute) autorelease];
        if (name != nil && (CTFontDescriptorGetSymbolicTraits((CTFontDescriptorRef) face) & traits) == traits)
            [names addObject: name];
    }
    return [names count] > 0 ? names : nil;
}

// The attributes that a search can look at.
static NSArray *searchedKeys(void) {
    return [NSArray arrayWithObjects: NSFontNameAttribute, NSFontFamilyAttribute, NSFontVisibleNameAttribute,
                                      NSFontFaceAttribute, NSFontTraitsAttribute, nil];
}

static BOOL hasSearchedKey(NSSet *keys) {
    return [keys intersectsSet: [NSSet setWithArray: searchedKeys()]];
}

// The attributes that the search looks at: the mandatory ones, or all if none is mandatory.
- (NSFontDescriptor *) _descriptorForMatchingKeys: (NSSet *) keys {
    BOOL all = !hasSearchedKey(keys);
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    for (NSString *key in searchedKeys()) {
        id value = [_attributes objectForKey: key];
        if (value != nil && (all || [keys containsObject: key]))
            [attributes setObject: value forKey: key];
    }
    return [NSFontDescriptor fontDescriptorWithFontAttributes: attributes];
}

- (NSArray *) _matchingFontNamesWithTraits: (BOOL) withTraits {
    NSString *name = [_attributes objectForKey: NSFontNameAttribute];
    if (name != nil) {
        // not the font that stands in for a name that no font has
        NSFont *font = O2FontHasFaceForName(name) ? [NSFont fontWithDescriptor: self size: 0] : nil;
        return font != nil ? [NSArray arrayWithObject: [font fontName]] : nil;
    }

    // the traits that CoreText gives for faces
    CTFontSymbolicTraits traits = !withTraits ? 0 : CTFontDescriptorGetSymbolicTraits((CTFontDescriptorRef) self) &
            (kCTFontTraitItalic | kCTFontTraitBold | kCTFontTraitExpanded | kCTFontTraitCondensed | kCTFontTraitMonoSpace);
    NSString *family = [_attributes objectForKey: NSFontFamilyAttribute];
    NSString *visibleName = [_attributes objectForKey: NSFontVisibleNameAttribute];
    NSString *face = [_attributes objectForKey: NSFontFaceAttribute];
    if (family == nil && visibleName == nil)
        return faceNames(_attributes, [NSArray arrayWithObject: NSFontFaceAttribute], traits);

    // A face that the family does not have is left out, and so is the visible name of another font, which
    // -fontDescriptorWithFamily: keeps.
    NSString *key = family != nil ? NSFontFamilyAttribute : NSFontVisibleNameAttribute;
    NSArray *names = nil;
    if (family != nil && visibleName != nil)
        names = faceNames(_attributes, [NSArray arrayWithObjects: key, NSFontVisibleNameAttribute, nil], traits);
    if (names == nil && face != nil)
        names = faceNames(_attributes, [NSArray arrayWithObjects: key, NSFontFaceAttribute, nil], traits);
    if (names == nil)
        names = faceNames(_attributes, [NSArray arrayWithObject: key], traits);
    // the visible name of a font that another one stands in for
    if (names == nil && family == nil && traits == 0 && O2FontHasFaceForName(visibleName)) {
        NSFont *font = [NSFont fontWithName: visibleName size: 0];
        names = font != nil ? [NSArray arrayWithObject: [font fontName]] : nil;
    }
    return names;
}

// Only the mandatory attributes count, and all of them if none is mandatory; the size and others that do not select a font are
// not looked at. No match gives nil, a match has only the name of its font, and if the descriptor has none of the mandatory
// attributes the match is the default font. Evidence: black-box observation on macOS
// 26.7.3 (tier 2). Differences: a name together with a family, a face or traits gives the font that +fontWithDescriptor:size:
// makes of them, where macOS finds nothing if the font of that name has not got them.
// Test: tests/appkit-font-descriptor-matching.m
- (NSArray *) matchingFontDescriptorsWithMandatoryKeys: (NSSet *) keys {
    NSFontDescriptor *wanted = [self _descriptorForMatchingKeys: keys];
    if (hasSearchedKey(keys) && [[wanted fontAttributes] count] == 0) {
        NSFontDescriptor *match = [wanted matchingFontDescriptorWithMandatoryKeys: nil];
        return match != nil ? [NSArray arrayWithObject: match] : nil;
    }

    NSArray *names = [wanted _matchingFontNamesWithTraits: YES];
    if (names == nil)
        return nil;
    NSMutableArray *result = [NSMutableArray arrayWithCapacity: [names count]];
    for (NSString *name in names)
        [result addObject: [NSFontDescriptor fontDescriptorWithName: name matrix: nil]];
    return result;
}

// The font of the descriptor if it is one of the matches, or the first match. Traits that no match has are left out.
- (NSFontDescriptor *) matchingFontDescriptorWithMandatoryKeys: (NSSet *) keys {
    NSFontDescriptor *wanted = [self _descriptorForMatchingKeys: keys];
    if ([[wanted fontAttributes] count] == 0) {
        NSString *name = [[NSFont fontWithDescriptor: wanted size: 0] fontName];
        return name != nil ? [NSFontDescriptor fontDescriptorWithName: name matrix: nil] : nil;
    }
    NSArray *names = [wanted _matchingFontNamesWithTraits: YES];
    if (names == nil && ![keys containsObject: NSFontTraitsAttribute])
        names = [wanted _matchingFontNamesWithTraits: NO];
    if (names == nil)
        return nil;

    NSString *own = [[NSFont fontWithDescriptor: self size: 0] fontName];
    NSString *name = [names containsObject: own] || [names containsObject: O2FontFaceNameForSystemName(own)]
            ? own : [names objectAtIndex: 0];
    return [NSFontDescriptor fontDescriptorWithName: name matrix: nil];
}

+ (NSFontDescriptor *) preferredFontDescriptorForTextStyle: (NSFontTextStyle) style
                                                   options: (NSDictionary<NSFontTextStyleOptionKey, id> *) options {
    if (style != nil) {
        CTFontDescriptorRef ctDescriptor = CTFontDescriptorCreateWithTextStyle((CFStringRef) style, NULL, NULL);
        if (ctDescriptor != NULL) {
            NSDictionary *attributes = [(NSDictionary *) CTFontDescriptorCopyAttributes(ctDescriptor) autorelease];
            CFRelease(ctDescriptor);
            if (attributes != nil)
                return [self fontDescriptorWithFontAttributes: attributes];
        }
    }
    return [[NSFont preferredFontForTextStyle: style options: options] fontDescriptor];
}

@end

// NSFontDescriptor and CTFontDescriptorRef are toll-free bridged. CoreText's
// descriptor functions given an NSFontDescriptor use the CoreText descriptor
// with the same attributes, made once (a descriptor does not change).
static char coreTextDescriptorKey;

@implementation NSFontDescriptor (CoreTextDescriptors)

- (CTFontDescriptorRef) _coreTextFontDescriptor {
    id descriptor = objc_getAssociatedObject(self, &coreTextDescriptorKey);
    if (descriptor == nil) {
        descriptor = [(id) CTFontDescriptorCreateWithAttributes(
                (CFDictionaryRef) [self fontAttributes]) autorelease];
        objc_setAssociatedObject(self, &coreTextDescriptorKey, descriptor,
                                 OBJC_ASSOCIATION_RETAIN);
    }
    return (CTFontDescriptorRef) descriptor;
}

@end

// A descriptor made with a CoreText function may be used as an
// NSFontDescriptor: CoreText's descriptor object sends NSFontDescriptor's
// messages to an NSFontDescriptor with its attributes.
@implementation KTFontDescriptor (NSFontDescriptorMessages)

- (id) forwardingTargetForSelector: (SEL) selector {
    if ([NSFontDescriptor instancesRespondToSelector: selector]) {
        NSDictionary *attributes = [(NSDictionary *)
                CTFontDescriptorCopyAttributes((CTFontDescriptorRef) self) autorelease];
        return [NSFontDescriptor fontDescriptorWithFontAttributes: attributes];
    }
    return [super forwardingTargetForSelector: selector];
}

- (BOOL) respondsToSelector: (SEL) selector {
    return [super respondsToSelector: selector] ||
           [NSFontDescriptor instancesRespondToSelector: selector];
}

@end

NSFontTextStyle const NSFontTextStyleLargeTitle = @"UICTFontTextStyleTitle0";
NSFontTextStyle const NSFontTextStyleTitle1 = @"UICTFontTextStyleTitle1";
NSFontTextStyle const NSFontTextStyleTitle2 = @"UICTFontTextStyleTitle2";
NSFontTextStyle const NSFontTextStyleTitle3 = @"UICTFontTextStyleTitle3";
NSFontTextStyle const NSFontTextStyleHeadline = @"UICTFontTextStyleHeadline";
NSFontTextStyle const NSFontTextStyleSubheadline = @"UICTFontTextStyleSubhead";
NSFontTextStyle const NSFontTextStyleBody = @"UICTFontTextStyleBody";
NSFontTextStyle const NSFontTextStyleCallout = @"UICTFontTextStyleCallout";
NSFontTextStyle const NSFontTextStyleFootnote = @"UICTFontTextStyleFootnote";
NSFontTextStyle const NSFontTextStyleCaption1 = @"UICTFontTextStyleCaption1";
NSFontTextStyle const NSFontTextStyleCaption2 = @"UICTFontTextStyleCaption2";
