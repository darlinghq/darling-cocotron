/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Declarations as in the macOS SDK's AppKit/NSAdaptiveImageGlyph.h.
#import <Foundation/NSAttributedString.h>
#import <CoreText/CTFont.h>
#import <AppKit/AppKitDefines.h>

@class UTType;

NS_ASSUME_NONNULL_BEGIN

@interface NSAdaptiveImageGlyph : NSObject <NSCopying, NSSecureCoding, CTAdaptiveImageProviding> {
@private
    // In the interface: the i386 and ppc slices (legacy Objective-C ABI) cannot take instance variables from the implementation.
    NSData *_imageContent;
}

- (instancetype)initWithImageContent:(NSData *)imageContent NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithCoder:(NSCoder *)coder NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (readonly) NSData *imageContent;
@property (readonly) NSString *contentIdentifier;
@property (readonly, copy) NSString *contentDescription;
@property (class, readonly) UTType *contentType;

@end

// Carried only by U+FFFC characters (probe X28).
APPKIT_EXPORT NSAttributedStringKey const NSAdaptiveImageGlyphAttributeName;

@interface NSAttributedString (NSAttributedStringAdaptiveImageGlyphConveniences)
+ (instancetype)attributedStringWithAdaptiveImageGlyph:(NSAdaptiveImageGlyph *)adaptiveImageGlyph attributes:(NSDictionary<NSAttributedStringKey, id> *)attributes;
@end

NS_ASSUME_NONNULL_END
