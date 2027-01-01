/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
#import <AppKit/NSAdaptiveImageGlyph.h>
#import <Foundation/NSCoder.h>
#import <Foundation/NSData.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#ifndef __ppc__
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#endif
#include "darling-ustring.h"

// GUESS: the coder key is not observable from the Swift API (X28 only shows the Codable keys).
static NSString *const NSAdaptiveImageGlyphImageContentKey = @"NSAdaptiveImageGlyphImageContent";

@implementation NSAdaptiveImageGlyph

+ (BOOL)supportsSecureCoding
{
    return YES;
}

- (instancetype)init
{
    [self release];
    [NSException raise:NSInvalidArgumentException format:@"-[NSAdaptiveImageGlyph init] is unavailable"];
    return nil;
}

// X28: any data is accepted without validating (garbage input). GUESS: the bytes are kept as given (X28 did
// not print imageContent) and nil raises (like CTAdaptiveImageGlyph).
- (instancetype)initWithImageContent:(NSData *)imageContent
{
    if (imageContent == nil)
    {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"-[NSAdaptiveImageGlyph initWithImageContent:]: nil image content"];
    }
    self = [super init];
    if (self != nil)
        _imageContent = [imageContent copy];
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder
{
    NSData *data = [coder decodeObjectOfClass:[NSData class] forKey:NSAdaptiveImageGlyphImageContentKey];
    if (data == nil)
    {
        [self release];
        return nil;
    }
    self = [super init];
    if (self != nil)
        _imageContent = [data copy];
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder
{
    [coder encodeObject:_imageContent forKey:NSAdaptiveImageGlyphImageContentKey];
}

- (void)dealloc
{
    [_imageContent release];
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
    return [self retain];
}

- (NSData *)imageContent
{
    return _imageContent;
}

// Observed empty for any content on macOS 26.1 (X28); a real glyph derives them from its metadata.
- (NSString *)contentIdentifier
{
    return @"";
}

- (NSString *)contentDescription
{
    return @"";
}

// X28: the content type is public.heic. UniformTypeIdentifiers is not in the ppc slice, so nil there.
+ (UTType *)contentType
{
#ifndef __ppc__
    return UTTypeHEIC;
#else
    return nil;
#endif
}

- (BOOL)isEqual:(id)other
{
    if (other == self)
        return YES;
    return [other isKindOfClass:[NSAdaptiveImageGlyph class]] &&
           [_imageContent isEqualToData:((NSAdaptiveImageGlyph *)other)->_imageContent];
}

- (NSUInteger)hash
{
    return [_imageContent hash];
}

// GUESS: not covered by X28; no image is rendered here.
- (CGImageRef)imageForProposedSize:(CGSize)proposedSize
                       scaleFactor:(CGFloat)scaleFactor
                       imageOffset:(CGPoint *)outImageOffset
                         imageSize:(CGSize *)outImageSize
{
    *outImageOffset = CGPointZero;
    *outImageSize = CGSizeZero;
    return NULL;
}

@end

// X28 item 4: the attribute is named CTAdaptiveImageProvider and is carried by U+FFFC characters.
NSAttributedStringKey const NSAdaptiveImageGlyphAttributeName = @"CTAdaptiveImageProvider";

@implementation NSAttributedString (NSAttributedStringAdaptiveImageGlyphConveniences)

+ (instancetype)attributedStringWithAdaptiveImageGlyph:(NSAdaptiveImageGlyph *)adaptiveImageGlyph attributes:(NSDictionary<NSAttributedStringKey, id> *)attributes
{
    NSMutableDictionary *attrs = [NSMutableDictionary dictionaryWithDictionary:attributes];
    [attrs setObject: adaptiveImageGlyph forKey: NSAdaptiveImageGlyphAttributeName];
    return [[[self alloc] initWithString:DARLING_USTR("￼") attributes:attrs] autorelease];
}

@end
