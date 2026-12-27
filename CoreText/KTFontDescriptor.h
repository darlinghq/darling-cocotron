/*
 This file is part of Darling.

 Copyright (C) 2026 Darling Developers

 Darling is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 Darling is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with Darling.  If not, see <http://www.gnu.org/licenses/>.
*/

#import <CoreText/CTFontDescriptor.h>
#import <Foundation/NSObject.h>

@class NSData, NSDictionary;

// The object behind a CTFontDescriptorRef: an immutable attribute
// dictionary, plus the font file contents for descriptors that
// CTFontManagerCreateFontDescriptorFromData made. The data is not an
// attribute, so CTFontDescriptorCopyAttributes does not report it.
@interface KTFontDescriptor : NSObject <NSCopying> {
    NSDictionary *_attributes;
    NSData *_fontData;
    int _faceIndex;
    // The CTFontDescriptorOptions the descriptor was made with.
    uint32_t _options;
}

- initWithAttributes: (NSDictionary *) attributes fontData: (NSData *) data;
- initWithAttributes: (NSDictionary *) attributes
            fontData: (NSData *) data
           faceIndex: (int) faceIndex;
- initWithAttributes: (NSDictionary *) attributes
            fontData: (NSData *) data
           faceIndex: (int) faceIndex
             options: (uint32_t) options;

- (NSDictionary *) attributes;
- (NSData *) fontData;
// Which face of the font data the descriptor describes: the data of a font
// collection or a font suitcase holds several.
- (int) faceIndex;
- (uint32_t) options;

@end

__attribute__((visibility("hidden")))
CTFontDescriptorRef KTFontDescriptorCreateWithFontData(CFDictionaryRef attributes,
                                                       CFDataRef data);

__attribute__((visibility("hidden")))
CTFontDescriptorRef KTFontDescriptorCreateWithFontDataAndFaceIndex(CFDictionaryRef attributes,
                                                                   CFDataRef data,
                                                                   int faceIndex);

// The face of the font data the descriptor describes; 0 without font data.
__attribute__((visibility("hidden")))
int KTFontDescriptorGetFaceIndex(CTFontDescriptorRef descriptor);

// Returns NULL unless the descriptor was made from font data. Not retained.
__attribute__((visibility("hidden")))
CFDataRef KTFontDescriptorGetFontData(CTFontDescriptorRef descriptor);

// Descriptor attribute (a CFBoolean) that CTFontCopyFontDescriptor() sets for the
// descriptor of a system UI font; read by CTFontDescriptorIsSystemUIFont().
__attribute__((visibility("hidden")))
extern const CFStringRef KTFontSystemUIAttribute;

// Descriptor attribute (a CFNumber holding a CTFontUIFontType) that
// CTFontCopyFontDescriptor() sets for the descriptor of a font made by
// CTFontCreateUIFontForLanguage(); read back by CTFontCreateWithFontDescriptor().
__attribute__((visibility("hidden")))
extern const CFStringRef KTFontUIFontTypeAttribute;

// The CSS weight (the OpenType usWeightClass scale, 1 to 1000) of a weight on
// the kCTFontWeightTrait scale.
__attribute__((visibility("hidden")))
CGFloat KTFontCSSWeightForWeightTrait(CGFloat weight, BOOL system);

// The CSS width (a percentage of the normal width, as the OpenType usWidthClass
// classes define it) of a width on the kCTFontWidthTrait scale.
__attribute__((visibility("hidden")))
CGFloat KTFontCSSWidthForWidthTrait(CGFloat width);
