/* Copyright (c) 2006-2007 Christopher J. W. Lloyd

 Permission is hereby granted, free of charge, to any person obtaining a copy of
 this software and associated documentation files (the "Software"), to deal in
 the Software without restriction, including without limitation the rights to
 use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
 of the Software, and to permit persons to whom the Software is furnished to do
 so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in all
 copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 SOFTWARE. */

// Original - Christopher Lloyd <cjwl@objc.net>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSFontManager.h>
#import <AppKit/NSRichTextWriter.h>
#import <AppKit/NSFileWrapper.h>
#import <AppKit/NSImage.h>
#import <AppKit/NSTextAttachment.h>

@implementation NSRichTextWriter

- initWithAttributedString: (NSAttributedString *) attributedString
                     range: (NSRange) range
{
    _attributedString = [attributedString retain];
    _string = [[_attributedString string] retain];
    _range = range;
    _data = [NSMutableData new];
    return self;
}

- (void) dealloc {
    [_attributedString release];
    [_string release];
    [_data release];
    [_attachmentDirectory release];
    [super dealloc];
}

+ (NSData *) dataWithAttributedString: (NSAttributedString *) attributedString
                                range: (NSRange) range
{
    return [self dataWithAttributedString: attributedString
                                    range: range
                      attachmentDirectory: nil];
}

+ (NSData *) dataWithAttributedString: (NSAttributedString *) attributedString
                                range: (NSRange) range
                  attachmentDirectory: (NSFileWrapper *) directory
{
    NSRichTextWriter *writer =
            [[self alloc] initWithAttributedString: attributedString
                                             range: range];
    writer->_attachmentDirectory = [directory retain];
    NSData *result = [[[writer generateData] retain] autorelease];

    [writer release];

    return result;
}

- (void) appendCString: (const char *) cString {
    [_data appendBytes: cString length: strlen(cString)];
}

- (void) appendStringFromRange: (NSRange) range {
    unichar characters[256];
    char rtf[256 * 8 + 1]; // the longest is "\\u65535?", and sprintf ends it with a zero

    while (range.length > 0) {
        NSUInteger count = MIN(range.length, sizeof(characters) / sizeof(characters[0]));
        size_t length = 0;

        [_string getCharacters: characters range: NSMakeRange(range.location, count)];
        for (NSUInteger i = 0; i < count; i++) {
            unichar code = characters[i];

            if (code > 127) {
                // "?" is for readers that do not know \u
                length += sprintf(rtf + length, "\\u%d?", code);
                continue;
            }
            if (code == '\n' || code == '\\' || code == '{' || code == '}')
                rtf[length++] = '\\';
            rtf[length++] = code;
        }
        [_data appendBytes: rtf length: length];
        range.location += count;
        range.length -= count;
    }
}

// The name the attachment's file got in the RTFD directory, or nil when it
// has no named file wrapper.
- (NSString *) addAttachmentFile: (NSTextAttachment *) attachment {
    NSFileWrapper *wrapper = [attachment fileWrapper];
    if ([[wrapper preferredFilename] length] == 0 && [[wrapper filename] length] > 0)
        [wrapper setPreferredFilename: [wrapper filename]];
    if ([[wrapper preferredFilename] length] == 0)
        return nil;
    return [_attachmentDirectory addFileWrapper: wrapper];
}

// QUIRK: the size written for an attachment is its image's size in points when
// the file is an image, otherwise a 32 point square (the size of a file icon).
// Not documented.
// Evidence: black-box observation on macOS 27 (tier 2, MC13.9 in the project's
// evidence notes: a 2x2 pixel PNG is written as 40x40 twips, a text file as
// 640x640).
// Test: test_quirk_rtfd_attachment_size in tests/appkit-rtfd-attachments.m
- (NSSize) sizeOfAttachment: (NSTextAttachment *) attachment {
    NSFileWrapper *wrapper = [attachment fileWrapper];
    NSData *contents = [wrapper isRegularFile] ? [wrapper regularFileContents] : nil;
    NSImage *image = contents != nil ? [[[NSImage alloc] initWithData: contents] autorelease] : nil;
    if (image != nil && [image size].width > 0 && [image size].height > 0)
        return [image size];
    return NSMakeSize(32, 32);
}

// QUIRK: an RTFD attachment is written as {{\NeXTGraphic name \width w
// \height h <newline>}<0xAC>}: sizes in twips and one raw 0xAC byte between the
// inner and the outer closing brace. Not documented.
// Evidence: black-box observation on macOS 27 of a TXT.rtf written by
// NSAttributedString (tier 2, MC13.9 and fixture rtfd/Attachment.rtfd).
// Test: test_quirk_rtfd_attachment_layout in tests/appkit-rtfd-attachments.m
- (void) appendAttachment: (NSTextAttachment *) attachment range: (NSRange) range {
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
        NSString *name = nil;
        if ([_string characterAtIndex: i] == NSAttachmentCharacter)
            name = [self addAttachmentFile: attachment];
        if (name == nil) {
            [self appendStringFromRange: NSMakeRange(i, 1)];
            continue;
        }
        NSSize size = [self sizeOfAttachment: attachment];
        NSString *group = [NSString
                stringWithFormat: @"{{\\NeXTGraphic %@ \\width%ld \\height%ld\n}",
                                  name, lround(size.width * 20),
                                  lround(size.height * 20)];
        [self appendCString: [group UTF8String]];
        [_data appendBytes: "\xAC}" length: 2];
    }
}

- (void) writeRichText {
    [self appendCString: "{\\rtf1\\ansi "];

    // Pass 1 : create the font & color tables
    NSMutableArray *colors = [NSMutableArray array];
    NSMutableArray *fonts = [NSMutableArray array];

    NSUInteger location = _range.location;
    NSUInteger limit = NSMaxRange(_range);
    while (location < limit) {
        NSRange effectiveRange;
        NSDictionary *attributes =
                [_attributedString attributesAtIndex: location
                                      effectiveRange: &effectiveRange];
        NSFont *font = [attributes objectForKey: NSFontAttributeName];
        NSColor *fontColor =
                [attributes objectForKey: NSForegroundColorAttributeName];
        NSColor *backgroundColor =
                [attributes objectForKey: NSBackgroundColorAttributeName];
        NSColor *underlineColor =
                [attributes objectForKey: NSUnderlineColorAttributeName];
        NSColor *strikeColor = [[attributes objectForKey: NSStrikethroughColorAttributeName]
                colorUsingColorSpaceName: NSCalibratedRGBColorSpace];

        fontColor =
                [fontColor colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        backgroundColor = [backgroundColor
                colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        underlineColor = [underlineColor
                colorUsingColorSpaceName: NSCalibratedRGBColorSpace];

        // The font table names the font itself; bold and italic are also
        // written as the \b and \i switches, which the reader applies to a
        // font that already has them without changing it.
        NSString *fontName = [font fontName];
        if (fontName && [fonts containsObject: fontName] == NO) {
            [fonts addObject: fontName];
        }
        if (fontColor && [colors containsObject: fontColor] == NO) {
            [colors addObject: fontColor];
        }
        if (backgroundColor && [colors containsObject: backgroundColor] == NO) {
            [colors addObject: backgroundColor];
            NSColor *whiteColor = [NSColor colorWithCalibratedRed: 1.
                                                            green: 1.
                                                             blue: 1.
                                                            alpha: 1.];
            if ([colors containsObject: whiteColor] == NO) {
                [colors addObject: whiteColor];
            }
        }
        if (underlineColor && [colors containsObject: underlineColor] == NO) {
            [colors addObject: underlineColor];
        }
        if (strikeColor && [colors containsObject: strikeColor] == NO) {
            [colors addObject: strikeColor];
        }

        if (effectiveRange.location < location) {
            effectiveRange.length = NSMaxRange(effectiveRange) - location;
            effectiveRange.location = location;
        }
        if (NSMaxRange(effectiveRange) > limit)
            effectiveRange.length = limit - effectiveRange.location;

        location = NSMaxRange(effectiveRange);
    }

    // Output the tables
    if (colors.count) {
        [self appendCString: "{\\colortbl "];
        for (NSColor *color in colors) {
            NSString *str = [NSString
                    stringWithFormat: @"\\red%ld\\green%ld\\blue%ld;",
                                      lroundf(color.redComponent * 255),
                                      lroundf(color.greenComponent * 255),
                                      lroundf(color.blueComponent * 255)];
            [self appendCString: [str UTF8String]];
        }
        [self appendCString: "}"];
    }
    if (fonts.count) {
        [self appendCString: "{\\fonttbl "];
        int i = 0;
        for (NSString *fontName in fonts) {
            NSString *str =
                    [NSString stringWithFormat: @"\\f%d\\fnil\\fcharset0 %@;",
                                                i++, fontName];
            [self appendCString: [str UTF8String]];
        }
        [self appendCString: "}"];
    }
    NSUInteger currentFontIdx = NSNotFound;
    BOOL isBold = NO;
    BOOL isItalic = NO;
    NSUInteger currentColorIdx = NSNotFound;
    NSUInteger currentBackgroundColorIdx = NSNotFound;
    NSUInteger currentUnderlineColorIdx = NSNotFound;
    NSInteger currentUnderlineStyle = NSUnderlineStyleNone;
    NSInteger currentStrikeStyle = NSUnderlineStyleNone;
    NSUInteger currentStrikeColorIdx = NSNotFound;
    int currentLevel = 0;
    int currentOffset = 0; // half points

    // Pass 2 : output the text & attributes
    location = _range.location;
    limit = NSMaxRange(_range);
    while (location < limit) {
        NSRange effectiveRange;
        NSDictionary *attributes =
                [_attributedString attributesAtIndex: location
                                      effectiveRange: &effectiveRange];
        NSFont *font = [attributes objectForKey: NSFontAttributeName];
        NSFontTraitMask traits =
                [[NSFontManager sharedFontManager] traitsOfFont: font];
        NSColor *color =
                [attributes objectForKey: NSForegroundColorAttributeName];
        NSColor *backgroundColor =
                [attributes objectForKey: NSBackgroundColorAttributeName];
        NSColor *underlineColor =
                [attributes objectForKey: NSUnderlineColorAttributeName];
        NSInteger underlineStyle = [[attributes
                objectForKey: NSUnderlineStyleAttributeName] integerValue];

        if (effectiveRange.location < location) {
            effectiveRange.length = NSMaxRange(effectiveRange) - location;
            effectiveRange.location = location;
        }
        if (NSMaxRange(effectiveRange) > limit)
            effectiveRange.length = limit - effectiveRange.location;

        if ((traits & NSBoldFontMask) && (isBold == NO))
            [self appendCString: "\\b "];

        if (((traits & NSBoldFontMask) == 0) && (isBold == YES))
            [self appendCString: "\\b0 "];
        isBold = (traits & NSBoldFontMask) != 0;

        if ((traits & NSItalicFontMask) && isItalic == NO)
            [self appendCString: "\\i "];

        if (((traits & NSItalicFontMask) == 0) && (isItalic == YES))
            [self appendCString: "\\i0 "];
        isItalic = (traits & NSItalicFontMask) != 0;

        if (underlineStyle != currentUnderlineStyle) {
            switch (underlineStyle) {
            case NSUnderlineStyleNone:
                [self appendCString: "\\ulnone "];
                break;
            case NSUnderlineStyleSingle:
                [self appendCString: "\\ul "];
                break;
            case NSUnderlineStyleThick:
                [self appendCString: "\\ulth "];
                break;
            case NSUnderlineStyleDouble:
                [self appendCString: "\\uldb "];
                break;
            default:
                break;
            }
            currentUnderlineStyle = underlineStyle;
        }

        NSInteger strikeStyle = [[attributes objectForKey: NSStrikethroughStyleAttributeName] integerValue];
        if ((strikeStyle & 0xFF) == 0) // a pattern without a line
            strikeStyle = NSUnderlineStyleNone;
        NSColor *strikeColor = [[attributes objectForKey: NSStrikethroughColorAttributeName]
                colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSUInteger strikeColorIdx = strikeStyle != NSUnderlineStyleNone && strikeColor != nil
                ? [colors indexOfObject: strikeColor] : NSNotFound;
        if (strikeStyle != currentStrikeStyle || strikeColorIdx != currentStrikeColorIdx) {
            // The end of the style ends its color too.
            if (currentStrikeStyle != NSUnderlineStyleNone)
                [self appendCString: "\\strike0 "];
            if (strikeStyle == NSUnderlineStyleDouble)
                [self appendCString: "\\striked1 "];
            else if (strikeStyle != NSUnderlineStyleNone)
                [self appendCString: "\\strike "]; // RTF has no other style
            if (strikeColorIdx != NSNotFound)
                [self appendCString: [[NSString stringWithFormat: @"\\strikec%lu ", (unsigned long) strikeColorIdx] UTF8String]];
            currentStrikeStyle = strikeStyle;
            currentStrikeColorIdx = strikeColorIdx;
        }

        int level = MAX([[attributes objectForKey: NSSuperscriptAttributeName] intValue], -INT_MAX);
        if (level != currentLevel) {
            NSString *control = @"\\nosupersub ";
            if (level == 1 || level == -1)
                control = level > 0 ? @"\\super " : @"\\sub ";
            else if (level != 0)
                control = [NSString stringWithFormat: level > 0 ? @"\\super%d " : @"\\sub%d ", abs(level)];
            [self appendCString: [control UTF8String]];
            currentLevel = level;
        }

        // Rounded down, as observed on macOS 26.
        CGFloat halfPoints = floor([[attributes objectForKey: NSBaselineOffsetAttributeName] doubleValue] * 2);
        int offset = fmax(-INT_MAX, fmin(INT_MAX, halfPoints));
        if (offset != currentOffset) {
            NSString *control = [NSString stringWithFormat: offset < 0 ? @"\\dn%d " : @"\\up%d ", abs(offset)];
            [self appendCString: [control UTF8String]];
            currentOffset = offset;
        }

        if (color) {
            color = [color colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            NSUInteger idx = [colors indexOfObject: color];
            if (idx != NSNotFound && idx != currentColorIdx) {
                NSString *colorNum = [NSString
                        stringWithFormat: @"\\cf%ld ", (unsigned long) idx];
                [self appendCString: [colorNum UTF8String]];
                currentColorIdx = idx;
            }
        }
        if (underlineColor) {
            underlineColor = [underlineColor
                    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            NSUInteger idx = [colors indexOfObject: underlineColor];
            if (idx != NSNotFound && idx != currentUnderlineColorIdx) {
                NSString *colorNum = [NSString
                        stringWithFormat: @"\\ulc%ld ", (unsigned long) idx];
                [self appendCString: [colorNum UTF8String]];
                currentUnderlineColorIdx = idx;
            }
        }
        if (backgroundColor == nil && currentBackgroundColorIdx != NSNotFound) {
            backgroundColor = [NSColor whiteColor];
        }
        if (backgroundColor) {
            backgroundColor = [backgroundColor
                    colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            NSUInteger idx = [colors indexOfObject: backgroundColor];
            if (idx != NSNotFound && idx != currentBackgroundColorIdx) {
                NSString *colorNum = [NSString
                        stringWithFormat: @"\\cb%ld ", (unsigned long) idx];
                [self appendCString: [colorNum UTF8String]];
                currentBackgroundColorIdx = idx;
            }
        }

        if (font) {
            NSUInteger idx = [fonts indexOfObject: [font fontName]];
            if (idx != NSNotFound && idx != currentFontIdx) {
                NSString *fontNum = [NSString
                        stringWithFormat: @"\\f%ld ", (unsigned long) idx];
                [self appendCString: [fontNum UTF8String]];
                currentFontIdx = idx;
            }
            NSString *fontSize =
                    [NSString stringWithFormat: @"\\fs%d ",
                                                (int) ([font pointSize] * 2.)];
            [self appendCString: [fontSize UTF8String]];
        }

        NSTextAttachment *attachment =
                [attributes objectForKey: NSAttachmentAttributeName];
        if (_attachmentDirectory != nil && attachment != nil)
            [self appendAttachment: attachment range: effectiveRange];
        else
            [self appendStringFromRange: effectiveRange];

        location = NSMaxRange(effectiveRange);
    }
    [self appendCString: "}"];
}

- (NSData *) generateData {
    [self writeRichText];
    return _data;
}

@end
