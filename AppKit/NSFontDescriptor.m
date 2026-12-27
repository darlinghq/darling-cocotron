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
#import <Foundation/NSDictionary.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>
#import <CoreText/CTFontDescriptor.h>
#import <CoreText/CTFontSPI.h>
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
        family = [[NSDisplay currentDisplay] fontFamilyNameForGenericFamily: generic];
        if (family == nil) {
            return nil;
        }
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

- (NSArray *) matchingFontDescriptorsWithMandatoryKeys: (NSSet *) keys {
    NSUnimplementedMethod();
    return nil;
}

- (NSFontDescriptor *) matchingFontDescriptorWithMandatoryKeys: (NSSet *) keys {
    NSUnimplementedMethod();
    return nil;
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
