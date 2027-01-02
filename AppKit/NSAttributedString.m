/* Copyright (c) 2006-2009 Christopher J. W. Lloyd <cjwl@objc.net>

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

#import <AppKit/NSTextTable.h>
#import <AppKit/NSTextTableBlock.h>
#import <AppKit/NSAttributedString.h>
#import <AppKit/NSColor.h>
#import <AppKit/NSFont.h>
#import <AppKit/NSParagraphStyle.h>
#import <AppKit/NSPasteboard.h>
#import <AppKit/NSPrivateConstants.h>
#import <AppKit/NSRaise.h>
#import <AppKit/NSRichTextReader.h>
#import <AppKit/NSRichTextWriter.h>
#import <AppKit/NSStringDrawer.h>
#import <AppKit/NSTextAttachment.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include "darling-ustring.h"

// Exported by AppKit; UIFoundation defines the other attribute and document
// keys.
NSAttributedStringKey NSUsesScreenFontsDocumentAttribute = @"UsesScreenFonts";

// Plain text of an HTML document, as the HTML import's string has it (black-box observation of
// -initWithData:options:documentAttributes:error: on macOS 10.14.4 and 26.7.3; where the two differ, 10.14.4 is
// followed): tags are dropped; outside <pre>, every run of white space is one space and none is written at the
// start of a line; block elements start and end on a line of their own; <br> is a newline; list items start with
// "\t\u2022\t", or "\t<n>.\t" in an ordered list; <script>, <style> and <title> contents and comments are dropped;
// the common and the numeric entities are decoded. A "<" that does not start a tag stays text.
// Test: appkit-attributed-string-html-import.m
static NSString *stringWithCodePoint(unsigned long cp)
{
    unichar u[2];
    NSUInteger n = 1;
    if (cp >= 0x10000) {
        cp -= 0x10000;
        u[0] = (unichar)(0xD800 + (cp >> 10));
        u[1] = (unichar)(0xDC00 + (cp & 0x3FF));
        n = 2;
    } else {
        u[0] = (unichar)cp;
    }
    return [NSString stringWithCharacters: u length: n];
}

// The text of the entity whose name (between "&" and ";") is given; nil when it is not one that is known.
// A numeric name is "#" and ASCII decimal digits, or "#x" and ASCII hex digits, and nothing else.
static NSString *decodeEntity(NSString *name)
{
    NSUInteger n = [name length];
    if (n > 1 && [name characterAtIndex: 0] == '#') {
        unichar x = [name characterAtIndex: 1];
        unsigned long base = (x == 'x' || x == 'X') ? 16 : 10;
        unsigned long cp = 0;
        NSUInteger i = base == 16 ? 2 : 1;
        if (i >= n)
            return nil;
        for (; i < n; i++) {
            unichar d = [name characterAtIndex: i];
            unsigned long v;
            if (d >= '0' && d <= '9')
                v = d - '0';
            else if (base == 16 && d >= 'a' && d <= 'f')
                v = d - 'a' + 10;
            else if (base == 16 && d >= 'A' && d <= 'F')
                v = d - 'A' + 10;
            else
                return nil;
            cp = cp * base + v;
            if (cp > 0x10FFFF)
                return nil;
        }
        if (cp == 0 || (cp >= 0xD800 && cp <= 0xDFFF))
            return nil;
        return stringWithCodePoint(cp);
    }
    return [name isEqual: @"amp"] ? @"&" : [name isEqual: @"lt"] ? @"<" : [name isEqual: @"gt"] ? @">"
        : [name isEqual: @"quot"] ? @"\"" : [name isEqual: @"apos"] ? @"'" : [name isEqual: @"nbsp"] ? DARLING_USTR("\u00A0") : nil;
}

static BOOL isASCIILetter(unichar c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');
}

static BOOL isHTMLSpace(unichar c)
{
    return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f';
}

static BOOL isHTMLBlockElement(NSString *name)
{
    return [name length] > 0 &&
        [@"|address|article|aside|blockquote|center|dd|div|dl|dt|fieldset|footer|form|h1|h2|h3|h4|h5|h6|header|hr|li|"
          "nav|ol|p|pre|section|table|td|th|tr|ul|" rangeOfString: [NSString stringWithFormat: @"|%@|", name]].location
            != NSNotFound;
}

enum { HTMLTextMaxListDepth = 16 };

// The plain text being written.
typedef struct {
    NSMutableString *out;
    unichar last;                        // the last character written, 0 before the first
    BOOL lineStart;                      // at the start of a line, or right after a list item's marker
    NSUInteger pre;                      // depth of <pre> elements
    NSUInteger lists;                    // depth of <ul> and <ol> elements
    long items[HTMLTextMaxListDepth];    // per list: -1 in a <ul>, else the number of the last item of the <ol>
} HTMLTextWriter;

static void writeRaw(HTMLTextWriter *w, NSString *text)
{
    NSUInteger n = [text length];
    if (n == 0)
        return;
    [w->out appendString: text];
    w->last = [text characterAtIndex: n - 1];
    w->lineStart = w->last == '\n';
}

// Text: outside <pre>, a run of white space is one space, and none at the start of a line.
static void writeText(HTMLTextWriter *w, NSString *text)
{
    NSUInteger n = [text length];
    if (n == 0)
        return;
    if (w->pre > 0) {
        writeRaw(w, text);
        return;
    }
    unichar *chars = malloc(n * sizeof(unichar));
    if (chars == NULL)
        return;
    [text getCharacters: chars range: NSMakeRange(0, n)];
    NSUInteger kept = 0;
    BOOL lineStart = w->lineStart || w->last == 0;
    unichar last = w->last;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = chars[i];
        if (isHTMLSpace(c)) {
            if (lineStart || last == ' ')
                continue;
            c = ' ';
        }
        chars[kept++] = c;
        last = c;
        lineStart = NO;
    }
    if (kept > 0) {
        [w->out appendString: [NSString stringWithCharacters: chars length: kept]];
        w->last = last;
        w->lineStart = NO;
    }
    free(chars);
}

// Ends the current line unless nothing is on it.
static void writeLineBreak(HTMLTextWriter *w)
{
    if (w->last != 0 && w->last != '\n')
        writeRaw(w, @"\n");
}

static void writeListMarker(HTMLTextWriter *w)
{
    NSString *marker = DARLING_USTR("\t\u2022\t");
    if (w->lists > 0 && w->lists <= HTMLTextMaxListDepth && w->items[w->lists - 1] >= 0)
        marker = [NSString stringWithFormat: @"\t%ld.\t", ++w->items[w->lists - 1]];
    writeRaw(w, marker);
    w->lineStart = YES;
}

static void writeElement(HTMLTextWriter *w, NSString *name, BOOL closing)
{
    if ([name isEqual: @"br"]) {
        if (!closing)
            writeRaw(w, @"\n");
        return;
    }
    if (!isHTMLBlockElement(name))
        return;
    writeLineBreak(w);
    if ([name isEqual: @"pre"]) {
        if (!closing)
            w->pre++;
        else if (w->pre > 0)
            w->pre--;
    } else if ([name isEqual: @"ul"] || [name isEqual: @"ol"]) {
        if (!closing) {
            if (w->lists < HTMLTextMaxListDepth)
                w->items[w->lists] = [name isEqual: @"ul"] ? -1 : 0;
            w->lists++;
        } else if (w->lists > 0) {
            w->lists--;
        }
    } else if ([name isEqual: @"li"] && !closing) {
        writeListMarker(w);
    }
}

static NSString *HTMLToPlainText(NSString *html)
{
    HTMLTextWriter w = { [NSMutableString stringWithCapacity: [html length]], 0, YES, 0, 0, { 0 } };
    NSUInteger length = [html length], i = 0, run = 0;
    while (i < length) {
        unichar c = [html characterAtIndex: i];
        BOOL tag = NO;
        if (c == '<' && i + 1 < length) {
            unichar next = [html characterAtIndex: i + 1];
            tag = isASCIILetter(next) || next == '/' || next == '!' || next == '?';
        }
        if (!tag && c != '&') {
            i++;
            continue;
        }
        if (i > run)
            writeText(&w, [html substringWithRange: NSMakeRange(run, i - run)]);
        run = i;
        if (tag) {
            if ([html compare: @"<!--" options: 0 range: NSMakeRange(i, MIN((NSUInteger)4, length - i))] == NSOrderedSame) {
                NSRange end = [html rangeOfString: @"-->" options: 0 range: NSMakeRange(i, length - i)];
                i = end.location == NSNotFound ? length : NSMaxRange(end);
                run = i;
                continue;
            }
            // the end of the tag: the first ">" that is not inside a quoted attribute value (a quote
            // starts a value only right after "=", any other quote character is ordinary)
            NSUInteger close = i + 1;
            unichar quote = 0, previous = 0;
            for (; close < length; close++) {
                unichar q = [html characterAtIndex: close];
                if (quote)
                    quote = q == quote ? 0 : quote;
                else if ((q == '"' || q == '\'') && previous == '=')
                    quote = q;
                else if (q == '>')
                    break;
                if (q != ' ' && q != '\t' && q != '\n' && q != '\r')
                    previous = q;
            }
            if (close == length)
                break;  // no end: the rest is text
            NSUInteger n = i + 1;
            BOOL closing = [html characterAtIndex: n] == '/';
            if (closing)
                n++;
            NSUInteger nameStart = n;
            while (n < close && (isASCIILetter([html characterAtIndex: n]) ||
                                 ([html characterAtIndex: n] >= '0' && [html characterAtIndex: n] <= '9')))
                n++;
            NSString *name = [[html substringWithRange: NSMakeRange(nameStart, n - nameStart)] lowercaseString];
            i = close + 1;
            if (!closing && ([name isEqual: @"script"] || [name isEqual: @"style"] || [name isEqual: @"title"])) {
                NSRange end = [html rangeOfString: [@"</" stringByAppendingString: name]
                                          options: NSCaseInsensitiveSearch range: NSMakeRange(i, length - i)];
                NSRange endClose = end.location == NSNotFound ? end
                    : [html rangeOfString: @">" options: 0 range: NSMakeRange(end.location, length - end.location)];
                i = endClose.location == NSNotFound ? length : NSMaxRange(endClose);
            } else {
                writeElement(&w, name, closing);
            }
            run = i;
        } else {
            NSUInteger semi = i + 1;
            while (semi < length && semi - i <= 10 && [html characterAtIndex: semi] != ';')
                semi++;
            NSString *decoded = semi < length && [html characterAtIndex: semi] == ';' && semi > i + 1
                ? decodeEntity([html substringWithRange: NSMakeRange(i + 1, semi - i - 1)]) : nil;
            if (decoded != nil) {
                writeText(&w, decoded);
                i = semi + 1;
                run = i;
            } else {
                i++;  // a "&" that is not an entity stays text, in the run that starts at it
            }
        }
    }
    if (run < length)
        writeText(&w, [html substringFromIndex: run]);
    return w.out;
}

@implementation NSAttributedString (NSAttributedString_AppKit)

#pragma mark -
#pragma mark Creating an NSAttributedString

+ (NSAttributedString *) attributedStringWithAttachment:
        (NSTextAttachment *) attachment
{
    unichar unicode = NSAttachmentCharacter;
    NSString *string = [NSString stringWithCharacters: &unicode length: 1];
    NSDictionary *attributes =
            [NSDictionary dictionaryWithObject: attachment
                                        forKey: NSAttachmentAttributeName];

    return [[[self alloc] initWithString: string
                              attributes: attributes] autorelease];
}

+ (NSAttributedString *) attributedStringWithAttachment: (NSTextAttachment *) attachment
                                             attributes: (NSDictionary *) attributes
{
    unichar unicode = NSAttachmentCharacter;
    NSString *string = [NSString stringWithCharacters: &unicode length: 1];
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary: attributes];
    [all setObject: attachment forKey: NSAttachmentAttributeName];

    return [[[self alloc] initWithString: string attributes: all] autorelease];
}

- (BOOL) prefersRTFDInRange: (NSRange) range {
    return [self containsAttachmentsInRange: range];
}

- initWithData: (NSData *) data
                   options: (NSDictionary *) options
        documentAttributes: (NSDictionary **) attributes
                     error: (NSError **) error
{
    NSString *docType = [options objectForKey:NSDocumentTypeDocumentAttribute];
   
    //Infer the document format if not provided
    if(docType == nil){
        //Extract a prefix from the document to identify the type
        //FIXME: use 64 bit ready types and check encoding
        char prefix[14];
        NSUInteger dataLength = [data length];
        
        if(dataLength < sizeof(prefix))
        {
            [data getBytes: prefix length: dataLength];
            prefix[dataLength] = 0;
        }
        else
        {
            [data getBytes: prefix length: sizeof(prefix)];
        }

        //Use the prefix to determine the document format
        // FIXME extend the list
        if (strncmp(prefix, "{\\rtf", 5) == 0)
        {
            docType = NSRTFTextDocumentType;
        }
        else if (strncasecmp(prefix, "<!doctype html", 14) == 0 ||
                 strncasecmp(prefix, "<head", 5) == 0 ||
                 strncasecmp(prefix, "<title", 6) == 0 ||
                 strncasecmp(prefix, "<html", 5) == 0 ||
                 strncmp(prefix, "<!--", 4) == 0 ||
                 strncasecmp(prefix, "<h1", 3) == 0)
        {
            docType = NSHTMLTextDocumentType;
        }
        else
        {
            docType = NSPlainTextDocumentType;
        }
    }

    //Read the document based on its type
    //TODO: Implement reading for all types
    if([docType isEqual: NSDocFormatTextDocumentType]){
        [self release];
        return nil;
    }
    else if([docType isEqual: NSMacSimpleTextDocumentType]){
        NSLog(@"NSAttributedString initFromData - dont know how to parse %@", docType);
        [self release];
        return nil;
    }
    else if([docType isEqual: NSOfficeOpenXMLTextDocumentType]){
        NSLog(@"NSAttributedString initFromData - dont know how to parse %@", docType);
        [self release];
        return nil;
    }
    else if([docType isEqual: NSOpenDocumentTextDocumentType]){
        NSLog(@"NSAttributedString initFromData - dont know how to parse %@", docType);
        [self release];
        return nil;
    }
    else if([docType isEqual: NSPlainTextDocumentType] || [docType isEqual: NSHTMLTextDocumentType]){
        // The given encoding, else UTF-8 falling back to Latin-1.
        NSNumber *encodingOption = [options objectForKey: NSCharacterEncodingDocumentOption];
        NSStringEncoding encoding = encodingOption ? [encodingOption unsignedIntegerValue] : NSUTF8StringEncoding;
        NSString *string = [[[NSString alloc] initWithData: data encoding: encoding] autorelease];
        if (string == nil && encodingOption == nil) {
            encoding = NSISOLatin1StringEncoding;
            string = [[[NSString alloc] initWithData: data encoding: encoding] autorelease];
        }
        if (string == nil) {
            if (error)
                *error = [NSError errorWithDomain: NSCocoaErrorDomain
                                             code: NSFileReadInapplicableStringEncodingError
                                         userInfo: nil];
            [self release];
            return nil;
        }
        if (attributes)
            *attributes = [NSDictionary dictionaryWithObjectsAndKeys:
                    docType, NSDocumentTypeDocumentAttribute,
                    [NSNumber numberWithUnsignedInteger: encoding], NSCharacterEncodingDocumentAttribute, nil];
        if ([docType isEqual: NSHTMLTextDocumentType])
            string = HTMLToPlainText(string);
        return [self initWithString: string];
    }
    else if([docType isEqual: NSRTFTextDocumentType]){
        return [self initWithRTF: data documentAttributes: attributes];
    }
    else if([docType isEqual: NSRTFDTextDocumentType]){
        NSLog(@"NSAttributedString initFromData - dont know how to parse %@", docType);
        [self release];
        return nil;
    }
    else if([docType isEqual: NSWebArchiveTextDocumentType]){
        NSLog(@"NSAttributedString initFromData - dont know how to parse %@", docType);
        [self release];
        return nil;
    }
    else if([docType isEqual: NSWordMLTextDocumentType]){
        NSLog(@"NSAttributedString initFromData - dont know how to parse %@", docType);
        [self release];
        return nil;
    }
    else {
        [self release];
        return nil;
    }
}

- initWithDocFormat: (NSData *) werd
        documentAttributes: (NSDictionary **) attributes
{
    NSUnimplementedMethod();
    return nil;
}

- initWithHTML: (NSData *) html
                   baseURL: (NSURL *) url
        documentAttributes: (NSDictionary **) attributes
{
    NSUnimplementedMethod();
    return nil;
}

- initWithHTML: (NSData *) html
        documentAttributes: (NSDictionary **) attributes
{
    NSUnimplementedMethod();
    return nil;
}

- initWithHTML: (NSData *) html
                   options: (NSDictionary *) options
        documentAttributes: (NSDictionary **) attributes
{
    NSUnimplementedMethod();
    return nil;
}

- initWithPath: (NSString *) path
        documentAttributes: (NSDictionary **) attributes
{
    NSAttributedString *string =
            [NSRichTextReader attributedStringWithContentsOfFile: path];
    if (string == nil) {
        [self release];
        return nil;
    }
    return [self initWithAttributedString: string];
}

- initWithRTF: (NSData *) rtf documentAttributes: (NSDictionary **) attributes {
    if (attributes)
        *attributes = [NSDictionary dictionaryWithObject: NSRTFTextDocumentType
                                                  forKey: NSDocumentTypeDocumentAttribute];
    NSAttributedString *string =
            [NSRichTextReader attributedStringWithData: rtf];
    if (string == nil) {
        [self release];
        return nil;
    }
    return [self initWithAttributedString: string];
}

// RTFD data is a serialized file wrapper (see -[NSFileWrapper serializedRepresentation]);
// plain RTF is not accepted.
- initWithRTFD: (NSData *) rtfd
        documentAttributes: (NSDictionary **) attributes
{
    NSFileWrapper *wrapper = [[NSFileWrapper alloc] initWithSerializedRepresentation: rtfd];

    if (wrapper == nil) {
        [self release];
        return nil;
    }
    self = [self initWithRTFDFileWrapper: wrapper documentAttributes: attributes];
    [wrapper release];
    if (self != nil && attributes != NULL)
        *attributes = [NSDictionary dictionaryWithObject: NSRTFDTextDocumentType
                                                  forKey: NSDocumentTypeDocumentAttribute];
    return self;
}

// The wrapper must be a directory holding the text as TXT.rtf; the other files in it are
// the attachments.
- initWithRTFDFileWrapper: (NSFileWrapper *) wrapper
        documentAttributes: (NSDictionary **) attributes
{
    NSDictionary *children = [wrapper isDirectory] ? [wrapper fileWrappers] : nil;
    NSFileWrapper *text = [children objectForKey: @"TXT.rtf"];
    NSData *rtf = [text isRegularFile] ? [text regularFileContents] : nil;
    NSAttributedString *string = nil;

    if (rtf != nil)
        string = [NSRichTextReader attributedStringWithData: rtf attachmentFileWrappers: children];
    if (string == nil) {
        [self release];
        return nil;
    }
    if (attributes)
        *attributes = [NSDictionary dictionary];
    return [self initWithAttributedString: string];
}

- initWithURL: (NSURL *) url documentAttributes: (NSDictionary **) attributes {
    NSUnimplementedMethod();
    return nil;
}

- initWithURL: (NSURL *) url
                   options: (NSDictionary *) options
        documentAttributes: (NSDictionary **) attributes
                     error: (NSError **) error
{
    NSData *data = [NSData dataWithContentsOfURL: url options: 0 error: error];
    if (data == nil) {
        [self release];
        return nil;
    }
    return [self initWithData: data options: options documentAttributes: attributes error: error]; 
}

#pragma mark -
#pragma mark Retrieving Font Attribute Information

- (BOOL) containsAttachments {
    return [self containsAttachmentsInRange: NSMakeRange(0, [self length])];
}

// QUIRK: the scan runs from the start of the range and stops at the first attachment run, and it raises NSRangeException only when it
// reaches an index at or past the end of the string. A range that runs past the end therefore answers YES when an attachment comes
// before the end, raises when it does not, and an empty range at or past the end answers NO (so does a range whose end wraps around).
// A non-empty range that starts at or past the end always raises. Not documented. Evidence: black-box
// observation on macOS 26.7.3 and Mac OS X 10.14.4 (tier 2), identical on both; see the ranges in the test.
// Test: appkit-attributed-string-attachments (the quirk checks named "range past the end ...")
- (BOOL) containsAttachmentsInRange: (NSRange) range {
    NSUInteger length = [self length];
    NSUInteger location = range.location, end = NSMaxRange(range);
    if (range.length > 0 && location >= length)
        [NSException raise: NSRangeException
                    format: @"{%lu, %lu} is not inside this attributed string of %lu characters",
                            (unsigned long) range.location, (unsigned long) range.length, (unsigned long) length];
    while (location < end) {
        if (location >= length)
            [NSException raise: NSRangeException
                        format: @"{%lu, %lu} is not inside this attributed string of %lu characters",
                                (unsigned long) range.location, (unsigned long) range.length, (unsigned long) length];
        NSRange effectiveRange;
        if ([self attribute: NSAttachmentAttributeName
                    atIndex: location
             effectiveRange: &effectiveRange] != nil)
            return YES;
        location = NSMaxRange(effectiveRange);
    }
    return NO;
}

static NSSet *fontAttributeKeySet = nil;
static pthread_once_t fontAttributeKeysOnce = PTHREAD_ONCE_INIT;

static void fontAttributeKeysInit(void) {
    fontAttributeKeySet = [[NSSet alloc] initWithObjects:
            NSFontAttributeName,
            NSForegroundColorAttributeName,
            NSBackgroundColorAttributeName,
            NSUnderlineStyleAttributeName,
            NSUnderlineColorAttributeName,
            NSKernAttributeName,
            NSLigatureAttributeName,
            NSStrikethroughStyleAttributeName,
            NSStrikethroughColorAttributeName,
            NSObliquenessAttributeName,
            NSStrokeWidthAttributeName,
            NSStrokeColorAttributeName,
            NSBaselineOffsetAttributeName,
            NSSuperscriptAttributeName,
            NSShadowAttributeName,
            NSExpansionAttributeName,
            nil];
}

// The attributes are those at the location of the range, read through -attributesAtIndex:effectiveRange:, so a
// location that string rejects raises NSRangeException there (the length of the range is not checked). Evidence:
// black-box observation on macOS 26.7.3 and 10.14.4 (tier 2): a range that starts inside the string and extends past
// its end is accepted, a location at or beyond the end raises, and the methods raise exactly when the attribute
// lookup does. Test: tests/appkit-attributed-string-font-ruler.m
// The character attributes that fontAttributesInRange: reports. Other attributes (the paragraph style, links,
// attachments, tool tips, cursors, spelling state, text alternatives and so on) are not part of it.
static NSSet *fontAttributeKeys(void) {
    pthread_once(&fontAttributeKeysOnce, fontAttributeKeysInit);
    return fontAttributeKeySet;
}

- (NSDictionary *) fontAttributesInRange: (NSRange) range {
    NSDictionary *attributes = [self attributesAtIndex: range.location effectiveRange: NULL];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSSet *allowed = fontAttributeKeys();
    for (NSString *key in attributes) {
        if ([allowed containsObject: key])
            [result setObject: [attributes objectForKey: key] forKey: key];
    }
    return [NSDictionary dictionaryWithDictionary: result];
}

- (NSDictionary *) rulerAttributesInRange: (NSRange) range {
    NSDictionary *attributes = [self attributesAtIndex: range.location effectiveRange: NULL];
    id paragraphStyle = [attributes objectForKey: NSParagraphStyleAttributeName];
    if (paragraphStyle != nil)
        return [NSDictionary dictionaryWithObject: paragraphStyle
                                           forKey: NSParagraphStyleAttributeName];
    return [NSDictionary dictionary];
}

#pragma mark -
#pragma mark Calculating Linguistic Units

- (NSRange) doubleClickAtIndex: (NSUInteger) location {
    NSRange result = NSMakeRange(location, 0);
    NSString *string = [self string];
    unsigned length = [string length];

    if (length == 0) {
        return result;
    }

    unichar character = [string characterAtIndex: location];
    NSCharacterSet *set;
    BOOL expand = NO;

    set = [NSCharacterSet alphanumericCharacterSet];
    if ([set characterIsMember: character])
        expand = YES;
    else {
        set = [NSCharacterSet whitespaceCharacterSet];
        if ([set characterIsMember: character])
            expand = YES;
    }

    if (expand) {
        for (; result.location != 0; result.location--, result.length++) {
            if (![set characterIsMember:
                                [string characterAtIndex: result.location - 1]])
                break;
        }

        for (; NSMaxRange(result) < length; result.length++) {
            if (![set characterIsMember:
                                [string characterAtIndex: NSMaxRange(result)]])
                break;
        }
    } else if (location < length)
        result.length = 1;

    return result;
}

- (NSUInteger) lineBreakBeforeIndex: (NSUInteger) index
                        withinRange: (NSRange) range
{
    NSString *string = [self string];
    NSUInteger length = [string length];

    if (length == 0 || range.length == 0 || range.location >= length ||
        index <= range.location)
        return NSNotFound;

    NSUInteger maxLen = length - range.location;
    NSUInteger rangeEnd = range.length < maxLen ? range.location + range.length : length;
    NSUInteger limit = index < rangeEnd ? index : rangeEnd;

    NSCharacterSet *breakSet = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSUInteger i = limit; i > range.location; i--) {
        unichar prev = [string characterAtIndex: i - 1];
        if (prev == 0x00A0 || prev == 0x202F)
            continue;
        if ([breakSet characterIsMember: prev] || prev == '-') {
            if (prev == '\r' && i < length && [string characterAtIndex: i] == '\n')
                continue;
            return i;
        }
    }
    return NSNotFound;
}

- (NSUInteger) lineBreakByHyphenatingBeforeIndex: (NSUInteger) index
                                     withinRange: (NSRange) range
{
    NSUnimplementedMethod();
    return 0;
}

// Only the link attribute is read: the documentation also says text that looks like a URL is
// recognised, without saying what looks like one.
// An index at or past the end of a non-empty string raises NSRangeException (macOS 10.14.4; macOS 26.7.3 raises
// NSInvalidArgumentException, the older, wider behaviour is followed), and so does a negative one. An empty string
// is not an error: any index gives nil and the range {0, 0}. Observed by black-box test on both systems; the
// test appkit-attributed-string-url-at-index.m pins it.
- (NSURL *) URLAtIndex: (NSUInteger) location effectiveRange: (NSRangePointer) effectiveRange {
    NSRange range;
    if ([self length] == 0) {
        if (effectiveRange != NULL)
            *effectiveRange = NSMakeRange(0, 0);
        return nil;
    }
    // The attribute lookup below does not check the index itself.
    if (location >= [self length])
        [NSException raise: NSRangeException
                    format: @"The index is not inside the attributed string"];
    id link = [self attribute: NSLinkAttributeName
                      atIndex: location
        longestEffectiveRange: &range
                      inRange: NSMakeRange(0, [self length])];
    NSURL *url = nil;

    // The link attribute holds an NSURL, or an NSString for one.
    if ([link isKindOfClass: [NSURL class]])
        url = link;
    else if ([link isKindOfClass: [NSString class]])
        url = [NSURL URLWithString: link];

    // The range is that of the link, or of the text around the index without a link when there is
    // no URL, which is what the documentation of effectiveRange says.
    if (effectiveRange != NULL)
        *effectiveRange = range;
    return url;
}

// A surrogate half is judged by the character of its pair, so that letters outside the basic plane are letters.
static BOOL isAlphanumericAt(NSString *string, NSUInteger index)
{
    NSCharacterSet *alphanumeric = [NSCharacterSet alphanumericCharacterSet];
    unichar character = [string characterAtIndex: index];
    if (CFStringIsSurrogateHighCharacter(character) && index + 1 < [string length]) {
        unichar low = [string characterAtIndex: index + 1];
        if (CFStringIsSurrogateLowCharacter(low))
            return [alphanumeric longCharacterIsMember: CFStringGetLongCharacterForSurrogatePair(character, low)];
    } else if (CFStringIsSurrogateLowCharacter(character) && index > 0) {
        unichar high = [string characterAtIndex: index - 1];
        if (CFStringIsSurrogateHighCharacter(high))
            return [alphanumeric longCharacterIsMember: CFStringGetLongCharacterForSurrogatePair(high, character)];
    }
    return [alphanumeric characterIsMember: character];
}

// A letter or digit, or a full stop or apostrophe between two of them ("a.b", "don't"), as on macOS 26.
static BOOL isWordCharacter(NSString *string, NSUInteger index)
{
    unichar character = [string characterAtIndex: index];
    if (isAlphanumericAt(string, index))
        return YES;
    return (character == '.' || character == '\'' || character == 0x2019) && index > 0 && index + 1 < [string length] &&
           isAlphanumericAt(string, index - 1) && isAlphanumericAt(string, index + 1);
}

// The end of the word at the index or after it, or the start of the word before it.
- (NSUInteger) nextWordFromIndex: (NSUInteger) location
                         forward: (BOOL) forward
{
    NSString *string = [self string];
    NSUInteger length = [string length], index = MIN(location, length);

    if (forward) {
        while (index < length && !isWordCharacter(string, index))
            index++;
        while (index < length && isWordCharacter(string, index))
            index++;
    } else {
        while (index > 0 && !isWordCharacter(string, index - 1))
            index--;
        while (index > 0 && isWordCharacter(string, index - 1))
            index--;
    }
    return index;
}

#pragma mark -
#pragma mark Calculating Ranges

static BOOL isParagraphSeparator(unichar ch) {
    return ch == '\n' || ch == '\r' || ch == 0x2029;
}

// Compute paragraph bounds within [0, length) so non-newline-terminated strings never scan past length.
static NSRange paragraphRangeAtIndex(NSString *string, NSUInteger length, NSUInteger index) {
    NSUInteger start = index;
    if (start > 0 && [string characterAtIndex: start] == '\n' &&
        [string characterAtIndex: start - 1] == '\r') {
        start--;
    }
    while (start > 0 && !isParagraphSeparator([string characterAtIndex: start - 1]))
        start--;

    NSUInteger end = index;
    while (end < length && !isParagraphSeparator([string characterAtIndex: end]))
        end++;
    if (end < length) {
        if ([string characterAtIndex: end] == '\r' &&
            end + 1 < length &&
            [string characterAtIndex: end + 1] == '\n') {
            end += 2;
        } else {
            end++;
        }
    }
    return NSMakeRange(start, end - start);
}

static NSArray *textListsAtIndex(NSAttributedString *attributedString,
                                 NSUInteger location)
{
    NSParagraphStyle *style =
            [attributedString attribute: NSParagraphStyleAttributeName
                                atIndex: location
                         effectiveRange: NULL];
    return [style textLists];
}

static BOOL paragraphContainsTextList(NSArray *lists, NSTextList *list) {
    return lists != nil && [lists indexOfObjectIdenticalTo: list] != NSNotFound;
}

- (NSInteger) itemNumberInTextList: (NSTextList *) list
                           atIndex: (NSUInteger) index
{
    NSString *string = [self string];
    NSUInteger length = [string length];

    // QUIRK: an index at or beyond the end of a non-empty string raises NSRangeException here, where
    // -rangeOfTextList:atIndex: answers {NSNotFound, 0}. Not documented. Evidence: black-box observation on
    // macOS 26.7.3 and 10.14.4 (tier 2): index == length and index > length of a 50 character string raise on both,
    // an empty string answers 0 for index 0 and a nil list answers 0.
    // Test: appkit-attributed-string-text-list (test_quirk_item_number_index_beyond_the_string_raises)
    if (length > 0 && index >= length)
        [NSException raise: NSRangeException
                    format: @"-itemNumberInTextList:atIndex: index %lu beyond string length %lu",
                            (unsigned long) index, (unsigned long) length];
    if (list == nil || index >= length)
        return 0;

    NSRange targetPara = paragraphRangeAtIndex(string, length, index);
    NSArray *targetLists = textListsAtIndex(self, targetPara.location);
    if (!paragraphContainsTextList(targetLists, list) ||
        [targetLists lastObject] != list)
        return 0;

    NSInteger itemNumber = 1;
    NSUInteger cursor = targetPara.location;
    while (cursor > 0) {
        NSRange prevPara = paragraphRangeAtIndex(string, length, cursor - 1);
        NSArray *prevLists = textListsAtIndex(self, prevPara.location);
        if (!paragraphContainsTextList(prevLists, list))
            break;
        if ([prevLists lastObject] == list)
            itemNumber++;
        cursor = prevPara.location;
    }
    return itemNumber;
}

static BOOL paragraphHasTextBlock(NSAttributedString *text, NSUInteger index, NSTextBlock *block, BOOL table) {
    NSParagraphStyle *style = [text attribute: NSParagraphStyleAttributeName atIndex: index effectiveRange: NULL];
    for (NSTextBlock *candidate in [style textBlocks]) {
        if (candidate == block)
            return YES;
        if (table && [candidate isKindOfClass: [NSTextTableBlock class]] && [(NSTextTableBlock *) candidate table] == block)
            return YES;
    }
    return NO;
}

static NSRange rangeContainingTextBlock(NSAttributedString *text, NSTextBlock *block, NSUInteger index, BOOL table) {
    NSString *string = [text string];
    NSUInteger length = [string length];
    if (block == nil || index >= length)
        return NSMakeRange(NSNotFound, 0);
    NSRange paragraph = paragraphRangeAtIndex(string, length, index);
    if (!paragraphHasTextBlock(text, paragraph.location, block, table))
        return NSMakeRange(NSNotFound, 0);

    NSUInteger start = paragraph.location;
    NSUInteger end = NSMaxRange(paragraph);
    while (start > 0) {
        NSRange previous = paragraphRangeAtIndex(string, length, start - 1);
        if (!paragraphHasTextBlock(text, previous.location, block, table))
            break;
        start = previous.location;
    }
    while (end < length && paragraphHasTextBlock(text, end, block, table))
        end = NSMaxRange(paragraphRangeAtIndex(string, length, end));
    return NSMakeRange(start, end - start);
}

- (NSRange) rangeOfTextBlock: (NSTextBlock *) block atIndex: (NSUInteger) index {
    return rangeContainingTextBlock(self, block, index, NO);
}

- (NSRange) rangeOfTextList: (NSTextList *) list atIndex: (NSUInteger) index {
    NSString *string = [self string];
    NSUInteger length = [string length];
    if (list == nil || index >= length)
        return NSMakeRange(NSNotFound, 0);

    NSRange targetPara = paragraphRangeAtIndex(string, length, index);
    if (!paragraphContainsTextList(textListsAtIndex(self, targetPara.location), list))
        return NSMakeRange(NSNotFound, 0);

    NSUInteger start = targetPara.location;
    while (start > 0) {
        NSRange prevPara = paragraphRangeAtIndex(string, length, start - 1);
        if (!paragraphContainsTextList(textListsAtIndex(self, prevPara.location), list))
            break;
        start = prevPara.location;
    }

    NSUInteger end = NSMaxRange(targetPara);
    while (end < length) {
        NSRange nextPara = paragraphRangeAtIndex(string, length, end);
        if (nextPara.length == 0)
            break;
        if (!paragraphContainsTextList(textListsAtIndex(self, nextPara.location), list))
            break;
        end = NSMaxRange(nextPara);
    }

    return NSMakeRange(start, end - start);
}

- (NSRange) rangeOfTextTable: (NSTextTable *) table atIndex: (NSUInteger) index {
    return rangeContainingTextBlock(self, table, index, YES);
}

#pragma mark -
#pragma mark Generating Data

- (NSFileWrapper *) RTFDFileWrapperFromRange: (NSRange) range
                          documentAttributes: (NSDictionary *) attributes
{
    NSMutableDictionary *rtfd = [NSMutableDictionary dictionaryWithDictionary: attributes];
    [rtfd setObject: NSRTFDTextDocumentType forKey: NSDocumentTypeDocumentAttribute];
    return [self fileWrapperFromRange: range documentAttributes: rtfd error: NULL];
}

// RTFD data is the serialized form of the RTFD file wrapper.
- (NSData *) RTFDFromRange: (NSRange) range
        documentAttributes: (NSDictionary *) attributes
{
    return [[self RTFDFileWrapperFromRange: range documentAttributes: attributes] serializedRepresentation];
}

- (NSData *) RTFFromRange: (NSRange) range
        documentAttributes: (NSDictionary *) attributes
{
    return [NSRichTextWriter dataWithAttributedString: self range: range];
}

// RTF, RTFD (the serialized RTFD wrapper) and plain text, by the
// NSDocumentTypeDocumentAttribute; plain text uses NSCharacterEncodingDocumentAttribute
// or UTF-8. Other types fail with an error.
- (NSData *) dataFromRange: (NSRange) range
        documentAttributes: (NSDictionary *) attributes
                     error: (NSError **) error
{
    NSString *type = [attributes objectForKey: NSDocumentTypeDocumentAttribute];
    NSData *data = nil;
    NSInteger code = NSFileWriteUnknownError;

    if ([type isEqualToString: NSRTFTextDocumentType])
        data = [self RTFFromRange: range documentAttributes: attributes];
    else if ([type isEqualToString: NSRTFDTextDocumentType])
        data = [self RTFDFromRange: range documentAttributes: attributes];
    else if ([type isEqualToString: NSPlainTextDocumentType]) {
        NSNumber *encoding = [attributes objectForKey: NSCharacterEncodingDocumentAttribute];
        data = [[[self string] substringWithRange: range]
                dataUsingEncoding: encoding ? [encoding unsignedIntegerValue] : NSUTF8StringEncoding];
        code = NSFileWriteInapplicableStringEncodingError;
    }

    if (data == nil && error)
        *error = [NSError errorWithDomain: NSCocoaErrorDomain code: code userInfo: nil];
    return data;
}

- (NSData *) docFormatFromRange: (NSRange) range
             documentAttributes: (NSDictionary *) attributes
{
    NSUnimplementedMethod();
    return 0;
}

// RTFD is a directory holding the rich text as TXT.rtf plus the attachments'
// files; other types are a regular file with dataFromRange:'s contents.
- (NSFileWrapper *) fileWrapperFromRange: (NSRange) range
                      documentAttributes: (NSDictionary *) attributes
                                   error: (NSError **) error
{
    if ([[attributes objectForKey: NSDocumentTypeDocumentAttribute] isEqualToString: NSRTFDTextDocumentType]) {
        NSFileWrapper *directory = [[[NSFileWrapper alloc] initDirectoryWithFileWrappers: [NSDictionary dictionary]] autorelease];
        NSData *rtf = [NSRichTextWriter dataWithAttributedString: self
                                                           range: range
                                             attachmentDirectory: directory];
        if (rtf == nil) {
            if (error)
                *error = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileWriteUnknownError userInfo: nil];
            return nil;
        }
        NSFileWrapper *text = [[[NSFileWrapper alloc] initRegularFileWithContents: rtf] autorelease];
        [text setPreferredFilename: @"TXT.rtf"];
        [directory addFileWrapper: text];
        return directory;
    }

    NSData *data = [self dataFromRange: range documentAttributes: attributes error: error];
    return data ? [[[NSFileWrapper alloc] initRegularFileWithContents: data] autorelease] : nil;
}

#pragma mark -
#pragma mark Drawing the string

- (void) drawAtPoint: (NSPoint) point {
    NSStringDrawer *drawer = [NSStringDrawer sharedStringDrawer];
    [drawer drawAttributedString: self atPoint: point inSize: NSZeroSize];
}

- (NSSize) size {
    NSStringDrawer *drawer = [NSStringDrawer sharedStringDrawer];
    NSSize size = [drawer sizeOfAttributedString: self inSize: NSZeroSize];
    return size;
}

#pragma mark -
#pragma mark Getting the Bounding Rectangle of Rendered Strings

#pragma mark -
#pragma mark Testing String Data Sources

+ (NSArray *) textTypes {
    NSUnimplementedMethod();
    return nil;
}

+ (NSArray *) textUnfilteredTypes {
    NSUnimplementedMethod();
    return nil;
}

#pragma mark -
#pragma mark Deprecated in 10.5

+ (NSArray *) textFileTypes {
    NSUnimplementedMethod();
    return nil;
}

+ (NSArray *) textPasteboardTypes {
    NSUnimplementedMethod();
    return nil;
}

+ (NSArray *) textUnfilteredFileTypes {
    NSUnimplementedMethod();
    return nil;
}

+ (NSArray *) textUnfilteredPasteboardTypes {
    NSUnimplementedMethod();
    return nil;
}

+ (NSArray *) readableTypesForPasteboard: (NSPasteboard *) pasteboard {
    return [NSArray arrayWithObjects: NSPasteboardTypeRTFD, NSPasteboardTypeRTF,
                                      NSPasteboardTypeString, nil];
}

@end

@implementation NSMutableAttributedString (NSMutableAttributedString_AppKit)

- (BOOL) readFromData: (NSData *) data
              options: (NSDictionary *) options
   documentAttributes: (NSDictionary **) attributes
                error: (NSError **) error
{
    NSAttributedString *read = [[NSAttributedString alloc] initWithData: data
                                                                options: options
                                                     documentAttributes: attributes
                                                                  error: error];
    if (read == nil)
        return NO;
    [self setAttributedString: read];
    [read release];
    return YES;
}

- (BOOL) readFromFileURL: (NSURL *) url
                 options: (NSDictionary *) options
      documentAttributes: (NSDictionary **) attributes
                   error: (NSError **) error
{
    return [self readFromURL: url options: options documentAttributes: attributes error: error];
}

@end

// Measured on macOS 26.7.3.
NSString *const NSReaderDelegateDocumentOption = @"ReaderDelegate";
