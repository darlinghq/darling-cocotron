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

#import <AppKit/NSAttributedString.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSText.h>

@interface NSMutableAttributedString (NSMutableString_AppKit)
- (void) fixAttachmentAttributeInRange: (NSRange) range;
- (void) updateAttachmentsFromPath: (NSString *) path;
- (void) superscriptRange: (NSRange) range;
- (void) subscriptRange: (NSRange) range;
- (void) unscriptRange: (NSRange) range;
- (BOOL) readFromData: (NSData *) data
              options: (NSDictionary *) options
   documentAttributes: (NSDictionary * _Nullable * _Nullable) attributes;
- (BOOL) readFromURL: (NSURL *) url
             options: (NSDictionary *) options
  documentAttributes: (NSDictionary * _Nullable * _Nullable) attributes;

- (void) fixFontAttributeInRange: (NSRange) range;
- (void) fixParagraphStyleAttributeInRange: (NSRange) range;
- (void) fixAttributesInRange: (NSRange) range;
// Attributes aren't fixed lazily: this fixes them at once.
- (void) invalidateAttributesInRange: (NSRange) range;
- (void) applyFontTraits: (NSFontTraitMask) traits range: (NSRange) range;
// Sets the alignment of the paragraph styles in the range.
- (void) setAlignment: (NSTextAlignment) alignment range: (NSRange) range;
// Sets the base writing direction of the paragraph styles in the range.
- (void) setBaseWritingDirection: (NSWritingDirection) direction
                           range: (NSRange) range;

- (BOOL) readFromURL: (NSURL *) url 
             options: (NSDictionary<NSAttributedStringDocumentReadingOptionKey, id> *) opts 
  documentAttributes: (NSDictionary<NSAttributedStringDocumentAttributeKey, id> * _Nullable *) dict 
               error: (NSError * _Nullable *)error;

- (void)addAttribute: (NSAttributedStringKey) name 
               value: (id) value 
               range: (NSRange) range;

@end
