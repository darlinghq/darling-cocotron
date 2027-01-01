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
#import <AppKit/NSFont.h>
#include "../CoreText/KTDefaultIgnorables.h"
#import <AppKit/NSFontManager.h>
#import <AppKit/NSMutableAttributedString.h>
#import <AppKit/NSMutableParagraphStyle.h>
#import <AppKit/NSTextAttachment.h>
#import <AppKit/UIFont.h>
#import <CoreText/CoreText.h>
#import <Foundation/NSFileWrapper.h>
#import <Foundation/NSException.h>
#include "darling-ustring.h"

// Whether the font lacks a glyph for a composed character sequence. With selectors, one for a variation selector counts
// (U+FE0E, U+FE0F), which can ask for another font.
#define LONGEST_SEQUENCE 64
static BOOL fontLacksGlyphForSequence(NSFont *font, NSString *sequence, BOOL selectors) {
    NSUInteger length = [sequence length];
    unichar chars[LONGEST_SEQUENCE];
    CGGlyph glyphs[LONGEST_SEQUENCE];
    if (length > LONGEST_SEQUENCE)
        return NO;
    [sequence getCharacters: chars range: NSMakeRange(0, length)];
    if (CTFontGetGlyphsForCharacters((CTFontRef) font, chars, glyphs, length))
        return NO;
    for (NSUInteger i = 0; i < length; i++) {
        BOOL lowSurrogate = i > 0 && CFStringIsSurrogateLowCharacter(chars[i]) &&
                CFStringIsSurrogateHighCharacter(chars[i - 1]);
        BOOL selector = chars[i] == 0xFE0E || chars[i] == 0xFE0F;
        if (glyphs[i] == 0 && !lowSurrogate && (selector ? selectors : !KTIsDefaultIgnorableCharacter(chars[i])))
            return YES;
    }
    return NO;
}

static BOOL isColorFont(NSFont *font) {
    return font != nil && (CTFontGetSymbolicTraits((CTFontRef) font) & kCTFontColorGlyphsTrait) != 0;
}

@implementation NSMutableAttributedString (NSMutableAttributedString_AppKit)

// The font that displays the text in the range of the characters when the
// font does not: the one CoreText picks for it, in the style and size of the
// given font. nil when no installed font covers the text.
- (NSFont *) _substituteFontForText: (NSString *) text userFont: (NSFont *) font {
    CTFontRef covering = CTFontCreateForString((CTFontRef) font, (CFStringRef) text,
                                               CFRangeMake(0, [text length]));
    if (covering == NULL)
        return nil;
    NSString *name = (NSString *) CTFontCopyPostScriptName(covering);
    // UIKit reads the attribute back as a UIFont. On macOS 27 a UIFont is substituted by a UIFont, too.
    // Test: tests/appkit-fix-font-uifont.m
    Class fonts = [font isKindOfClass: [UIFont class]] ? [UIFont class] : [NSFont class];
    NSFont *substitute = name != nil ? [fonts fontWithName: name size: [font pointSize]] : nil;
    [name release];
    CFRelease(covering);
    return substitute;
}

// A composed character sequence gets one font for all of it, also when the range ends inside it, as observed on macOS 26
// (black-box). Test: tests/appkit-fix-font-sequences.m
- (void) fixFontAttributeInRange: (NSRange) range {
    NSString *string = [self string];
    // A range beyond the text raises in the loop below.
    if (range.length > 0 && range.location < [string length] && range.length <= [string length] - range.location)
        range = [string rangeOfComposedCharacterSequencesForRange: range];
    unsigned location = range.location;
    unsigned limit = NSMaxRange(range);

    // Check that all of the chars in the range are supported by the font
    // attribute Else, change the font attribute to one supporting these chars
    NSCharacterSet *blankChars =
            [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSCharacterSet *controlChars = [NSCharacterSet controlCharacterSet];
    NSUInteger sequenceEnd = 0; // finding a sequence takes time in proportion to its length: once each
    while (location < limit) {
        NSRange effectiveRange;
        NSUInteger fixed = location;
        NSFont *font = [self attribute: NSFontAttributeName
                               atIndex: location
                        effectiveRange: &effectiveRange];
        if (font == nil) {
            // We really need a font for doing font substitution
            // Use the default attribute value
            // Note that if no substitution is needed, then we'll keep the no
            // font info
            font = NSFontAttributeInDictionary(nil);
        }
        if (font) {
            NSCharacterSet *fontCharSet = nil;
            NSRange testRange = NSIntersectionRange(NSMakeRange(location, limit - location), effectiveRange);
            unichar *chars = malloc(sizeof(unichar) * testRange.length);
            if (chars) {
                [string getCharacters: chars range: testRange];
                for (int i = 0; i < testRange.length; ++i) {
                    unichar charToTest = chars[i];
                    NSUInteger units = 1;
                    NSUInteger position = i + testRange.location;
                    // Characters below U+0300 do not combine with each other.
                    BOOL plain = charToTest < 0x0300 && i + 1 < testRange.length && chars[i + 1] < 0x0300;
                    NSRange sequence = NSMakeRange(position, 1);
                    if (!plain && position >= sequenceEnd && ![blankChars characterIsMember: charToTest] &&
                        ![controlChars characterIsMember: charToTest]) {
                        sequence = [string rangeOfComposedCharacterSequenceAtIndex: position];
                        sequenceEnd = NSMaxRange(sequence);
                    }
                    // An emoji may take a color font even where the font has a glyph for it: CoreText decides.
                    BOOL emoji = (charToTest >= 0xD83C && charToTest <= 0xD83E) || (charToTest >= 0x2300 && charToTest < 0x2C00);
                    if (sequence.location == position && (sequence.length > 1 || emoji)) {
                        NSString *text = [string substringWithRange: sequence];
                        emoji = emoji || [text rangeOfString: DARLING_USTR("\uFE0F") options: NSLiteralSearch].length > 0;
                        BOOL lacks = fontLacksGlyphForSequence(font, text, YES);
                        NSFont *substitute = emoji || lacks ? [self _substituteFontForText: text userFont: font] : nil;
                        BOOL color = isColorFont(substitute) && !isColorFont(font);
                        // Without a font for all of it, each character is looked at on its own below.
                        // A font that lacks only the selector can be its own substitute: the font object stays as it is.
                        if (substitute != nil && !color &&
                            (!lacks || [[substitute fontName] isEqualToString: [font fontName]] ||
                             fontLacksGlyphForSequence(substitute, text, NO)))
                            // The rest of a sequence that starts in a font for all of it takes that font.
                            substitute = NSMaxRange(sequence) > NSMaxRange(effectiveRange) && !fontLacksGlyphForSequence(font, text, NO)
                                    ? font : nil;
                        if (substitute != nil) {
                            if (![substitute isEqual: font] || NSMaxRange(sequence) > NSMaxRange(effectiveRange))
                                [self addAttribute: NSFontAttributeName value: substitute range: sequence];
                            fixed = NSMaxRange(sequence);
                            i += sequence.length - 1;
                            continue;
                        }
                    }
                    // A surrogate pair is one character.
                    if (charToTest >= 0xD800 && charToTest <= 0xDBFF && i + 1 < testRange.length &&
                        chars[i + 1] >= 0xDC00 && chars[i + 1] <= 0xDFFF)
                        units = 2;
                    // No need to process blanks
                    if ([blankChars characterIsMember: charToTest] == NO &&
                        [controlChars characterIsMember: charToTest] == NO &&
                        !KTIsDefaultIgnorableCharacter(charToTest) &&
                        // An attachment's character has no glyph to look for: it keeps its font.
                        !(charToTest == NSAttachmentCharacter &&
                          [self attribute: NSAttachmentAttributeName atIndex: i + testRange.location
                                  effectiveRange: NULL] != nil)) {
                        if (fontCharSet == nil) {
                            fontCharSet = [font coveredCharacterSet];
                        }
                        CGGlyph glyphs[2];
                        BOOL covered = units == 1 ? [fontCharSet characterIsMember: charToTest]
                                : CTFontGetGlyphsForCharacters((CTFontRef) font, chars + i, glyphs, 2);
                        NSFont *substitute = nil;
                        if (!covered) {
                            NSString *character = [string substringWithRange:
                                    NSMakeRange(i + testRange.location, units)];
                            substitute = [self _substituteFontForText: character userFont: font];
                        }
                        if (substitute != nil) {
                            [self addAttribute: NSFontAttributeName
                                         value: substitute
                                         range: NSMakeRange(i + testRange.location, units)];
                        }
                    }
                    i += units - 1;
                }
                free(chars);
            }
        }
        location = MAX(NSMaxRange(effectiveRange), fixed);
    }
}

// Gives each paragraph the style of its first character, or none if that has none. A range that starts inside a
// paragraph goes on with the style before it, and the last paragraph is fixed to its end (observed on macOS 26).
// Test: tests/appkit-fix-paragraph-style.m
- (void) fixParagraphStyleAttributeInRange: (NSRange) range {
    NSString *string = [self string];
    NSUInteger length = [string length], location = range.location;
    if (location >= length)
        return;
    NSUInteger end = location + MIN(range.length, length - location);
    NSRange paragraph = [string paragraphRangeForRange: NSMakeRange(location, 0)];
    NSUInteger source = location > paragraph.location ? location - 1 : location;

    while (location < end || source < location) {
        NSUInteger paragraphEnd = NSMaxRange(paragraph);
        NSRange run;
        NSParagraphStyle *style = [self attribute: NSParagraphStyleAttributeName atIndex: source effectiveRange: &run];
        BOOL same = YES;
        while (same && NSMaxRange(run) < paragraphEnd) {
            NSParagraphStyle *other = [self attribute: NSParagraphStyleAttributeName atIndex: NSMaxRange(run) effectiveRange: &run];
            same = other == style || [other isEqual: style];
        }
        // Text that needs no change is not edited, so it is not laid out again.
        if (!same) {
            NSRange changed = NSMakeRange(location, paragraphEnd - location);
            if (style != nil)
                [self addAttribute: NSParagraphStyleAttributeName value: [[style retain] autorelease] range: changed];
            else
                [self removeAttribute: NSParagraphStyleAttributeName range: changed];
        }
        source = location = paragraphEnd;
        if (location < end)
            paragraph = [string paragraphRangeForRange: NSMakeRange(location, 0)];
    }
}

static void checkAttributeRange(NSAttributedString *string, NSRange range) {
    NSUInteger length = [string length];
    if (range.location > length || range.length > length - range.location)
        [NSException raise: NSRangeException format: @"range %@ is outside the attributed string",
                     NSStringFromRange(range)];
}

- (void) fixAttachmentAttributeInRange: (NSRange) range {
    checkAttributeRange(self, range);
    if (range.length == 0)
        return;

    NSString *string = [self string];
    [self beginEditing];
    @try {
        for (NSUInteger index = range.location; index < NSMaxRange(range);) {
            NSRange run;
            id attachment = [self attribute: NSAttachmentAttributeName atIndex: index effectiveRange: &run];
            run = NSIntersectionRange(run, range);
            if (attachment != nil) {
                NSUInteger next = index;
                while (next < NSMaxRange(run)) {
                    NSUInteger start = next;
                    while (next < NSMaxRange(run) && [string characterAtIndex: next] != NSAttachmentCharacter)
                        next++;
                    if (next != start)
                        [self removeAttribute: NSAttachmentAttributeName range: NSMakeRange(start, next - start)];
                    if (next < NSMaxRange(run))
                        next++;
                }
            }
            index = NSMaxRange(run);
        }
    } @finally {
        [self endEditing];
    }
}

- (void) updateAttachmentsFromPath: (NSString *) path {
    if ([path length] == 0)
        return;
    for (NSUInteger index = 0, end = [self length]; index < end;) {
        NSRange run;
        NSTextAttachment *attachment = [self attribute: NSAttachmentAttributeName atIndex: index effectiveRange: &run];
        index = NSMaxRange(run);
        if (![attachment isKindOfClass: [NSTextAttachment class]])
            continue;
        NSFileWrapper *old = [attachment fileWrapper];
        NSString *name = [old filename] ?: [old preferredFilename];
        if ([name length] == 0)
            continue;
        NSString *filename = [path stringByAppendingPathComponent: [name lastPathComponent]];
        NSFileWrapper *wrapper = [[NSFileWrapper alloc] initWithURL: [NSURL fileURLWithPath: filename]
                                                            options: NSFileWrapperReadingImmediate error: NULL];
        if (wrapper != nil) {
            [attachment setFileWrapper: wrapper];
            [wrapper release];
        }
    }
}

static void changeSuperscript(NSMutableAttributedString *string, NSRange range, NSInteger step) {
    checkAttributeRange(string, range);
    if (range.length == 0)
        return;
    if (step == 0) {
        [string removeAttribute: NSSuperscriptAttributeName range: range];
        return;
    }

    [string beginEditing];
    @try {
        for (NSUInteger index = range.location; index < NSMaxRange(range);) {
            NSRange run;
            NSInteger value = [[string attribute: NSSuperscriptAttributeName atIndex: index
                            longestEffectiveRange: &run inRange: range] integerValue];
            if (step > 0 && value < NSIntegerMax)
                value++;
            if (step < 0 && value > NSIntegerMin)
                value--;
            if (value == 0)
                [string removeAttribute: NSSuperscriptAttributeName range: run];
            else
                [string addAttribute: NSSuperscriptAttributeName value: [NSNumber numberWithInteger: value] range: run];
            index = NSMaxRange(run);
        }
    } @finally {
        [string endEditing];
    }
}

- (void) superscriptRange: (NSRange) range {
    changeSuperscript(self, range, 1);
}

- (void) subscriptRange: (NSRange) range {
    changeSuperscript(self, range, -1);
}

- (void) unscriptRange: (NSRange) range {
    changeSuperscript(self, range, 0);
}

- (void) fixAttributesInRange: (NSRange) range {
    [self fixFontAttributeInRange: range];
    [self fixParagraphStyleAttributeInRange: range];
    [self fixAttachmentAttributeInRange: range];
}

- (void) invalidateAttributesInRange: (NSRange) range {
    [self fixAttributesInRange: range];
}

// An empty range does nothing and does not start an editing batch. Any other
// range starts one, and a range whose end (computed as NSMaxRange does, which
// wraps around) is beyond the string raises NSRangeException with the batch left
// open (observed on macOS 10.14.4 and 26.7.3).
// Test: tests/appkit-mutable-attributed-string-ranges.m
- (void) applyFontTraits: (NSFontTraitMask) traits range: (NSRange) range {
    if (range.length == 0)
        return;

    [self beginEditing];

    NSUInteger length = [self length];
    NSUInteger limit = NSMaxRange(range);
    if (limit > length)
        [NSException raise: NSRangeException
                    format: @"%@: range %@ beyond length %lu",
                            NSStringFromSelector(_cmd),
                            NSStringFromRange(range),
                            (unsigned long) length];

    NSUInteger location = range.location;

    while (location < limit) {
        NSRange effectiveRange;
        NSMutableDictionary *attributes = [[[self
                attributesAtIndex: location
                   effectiveRange: &effectiveRange] mutableCopy] autorelease];
        effectiveRange = NSIntersectionRange(
                effectiveRange, NSMakeRange(location, limit - location));
        if (effectiveRange.length == 0)
            break;

        NSFont *font = NSFontAttributeInDictionary(attributes);

        font = [[NSFontManager sharedFontManager] convertFont: font
                                                  toHaveTrait: traits];
        if (font != nil)
            [attributes setObject: font forKey: NSFontAttributeName];

        [self setAttributes: attributes range: effectiveRange];

        location = NSMaxRange(effectiveRange);
    }
    [self endEditing];
}

- (void) setAlignment: (NSTextAlignment) alignment range: (NSRange) range {
    NSUInteger length = [self length];
    if (range.location > length || range.length > length - range.location)
        [NSException raise: NSRangeException
                    format: @"%@: range %@ beyond length %lu",
                            NSStringFromSelector(_cmd),
                            NSStringFromRange(range),
                            (unsigned long) length];

    NSUInteger end = range.location + range.length;
    [self beginEditing];
    NSUInteger location = range.location;
    while (location < end) {
        NSRange effectiveRange;
        NSParagraphStyle *style = [self attribute: NSParagraphStyleAttributeName
                                          atIndex: location
                                   effectiveRange: &effectiveRange];
        effectiveRange = NSIntersectionRange(
                effectiveRange, NSMakeRange(location, end - location));
        if (effectiveRange.length == 0)
            break;
        NSMutableParagraphStyle *changed =
                [(style ? style : [NSParagraphStyle defaultParagraphStyle])
                        mutableCopy];
        [changed setAlignment: alignment];
        [self addAttribute: NSParagraphStyleAttributeName
                     value: changed
                     range: effectiveRange];
        [changed release];
        location = NSMaxRange(effectiveRange);
    }
    [self endEditing];
}

// Range handling as for -applyFontTraits:range: above.
- (void) setBaseWritingDirection: (NSWritingDirection) direction
                           range: (NSRange) range
{
    if (range.length == 0)
        return;

    [self beginEditing];

    NSUInteger length = [self length];
    NSUInteger end = NSMaxRange(range);
    if (end > length)
        [NSException raise: NSRangeException
                    format: @"%@: range %@ beyond length %lu",
                            NSStringFromSelector(_cmd),
                            NSStringFromRange(range),
                            (unsigned long) length];

    NSUInteger location = range.location;
    while (location < end) {
        NSRange effectiveRange;
        NSParagraphStyle *style = [self attribute: NSParagraphStyleAttributeName
                                          atIndex: location
                                   effectiveRange: &effectiveRange];
        effectiveRange = NSIntersectionRange(
                effectiveRange, NSMakeRange(location, end - location));
        if (effectiveRange.length == 0)
            break;
        NSMutableParagraphStyle *changed =
                [(style ? style : [NSParagraphStyle defaultParagraphStyle])
                        mutableCopy];
        [changed setBaseWritingDirection: direction];
        [self addAttribute: NSParagraphStyleAttributeName
                     value: changed
                     range: effectiveRange];
        [changed release];
        location = NSMaxRange(effectiveRange);
    }
    [self endEditing];
}

- (BOOL) readFromData: (NSData *) data options: (NSDictionary *) options
   documentAttributes: (NSDictionary **) attributes {
    return [self readFromData: data options: options documentAttributes: attributes error: NULL];
}

- (BOOL) readFromURL: (NSURL *) url options: (NSDictionary *) options
   documentAttributes: (NSDictionary **) attributes {
    return [self readFromURL: url options: options documentAttributes: attributes error: NULL];
}

- (BOOL) readFromURL: (NSURL *) url
             options: (NSDictionary<NSAttributedStringDocumentReadingOptionKey, id> *) opts
  documentAttributes: (NSDictionary<NSAttributedStringDocumentAttributeKey, id> *_Nullable *) dict
               error: (NSError *_Nullable *) error
{
    NSAttributedString *str = [NSAttributedString alloc];
    str = [str initWithURL: url
                   options: opts
        documentAttributes: dict
                     error: error];
    if (str == nil) {
        return NO;
    }
    [self setAttributedString: str];
    [str release];
    return YES;
}

@end
