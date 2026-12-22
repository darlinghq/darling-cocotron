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

#import <AppKit/NSFontManager.h>

// family name = "Courier", typeface name = "Courier Bold", trait name = "Bold"
// -[NSFont fontName] returns a typeface name

@class NSFont;
@class NSFontTypeface;

@interface NSFontFamily : NSObject {
    NSString *_name;
    NSMutableArray *_typefaces;
    BOOL _typefacesLoaded;
    BOOL _installed;
}

+ (NSArray *) allFontFamilyNames;
+ (NSFontFamily *) fontFamilyWithName: (NSString *) name;
// A family the display reports, or nil. fontFamilyWithName: pretends to have any name; this does not.
+ (NSFontFamily *) installedFontFamilyWithName: (NSString *) name;
+ (NSFontFamily *) fontFamilyWithTypefaceName: (NSString *) name;
// The installed family a font of this name is drawn with: the one that lists it, else the one the display substitutes for a name
// no family lists (the system font "San Francisco"); nil when the display substitutes none. This lookup adds no family to the list.
+ (NSFontFamily *) fontFamilyForFontName: (NSString *) name;
+ (NSFontTypeface *) fontTypefaceWithName: (NSString *) name;

- initWithName: (NSString *) name;

- (NSString *) name;

- (NSFontTypeface *) typefaceWithName: (NSString *) name;
- (NSFontTypeface *) typefaceWithTraits: (NSFontTraitMask) traits;

- (void) addTypeface: (NSFontTypeface *) typeface;
- (void) addTypefaces: (NSArray *) typefaces;

- (NSArray *) typefaces;

+ (NSFontTraitMask) _traitsForCoreTextSymbolicTraits: (uint32_t) symbolic;
// The traits of a typeface, or, for a font that no installed family lists (typeface nil), those CoreText reports for it.
+ (NSFontTraitMask) _traitsOfFont: (NSFont *) font typeface: (NSFontTypeface *) typeface;
@end
