/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Reading RTF: formatting set inside a group ends with the group, the
// document information group is not text, the characters a
// \uN is followed by for readers without Unicode (\ucN of them, a \'hh
// counting as one, ending at a group boundary) are dropped, and a font-table
// entry without a name, or a \f that names no entry, still gives the text.
// Expectations come from observing macOS 26.7.3 and 10.14.4 with these
// inputs; the font of the last cases is not compared, only the text.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static NSAttributedString *readRTF(const char *rtf, NSString **error) {
    NSData *data = [NSData dataWithBytes: rtf length: strlen(rtf)];
    NSAttributedString *s = nil;

    *error = nil;
    @try {
        s = [[[NSAttributedString alloc] initWithRTF: data
                                  documentAttributes: NULL] autorelease];
    } @catch (NSException *e) {
        *error = [NSString stringWithFormat: @"exception %@", [e reason]];
        return nil;
    }
    if (s == nil)
        *error = @"(nil)";
    return s;
}

static NSString *textOf(const char *rtf) {
    NSString *error;
    NSAttributedString *s = readRTF(rtf, &error);
    return s ? [s string] : error;
}

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

// The text after a group has the formatting from before it
static void testGroupsScopeFormatting(void) {
    NSString *error;
    NSAttributedString *s =
            readRTF("{\\rtf1\\ansi{\\colortbl;\\red0\\green0\\blue255;}"
                 "a{\\ul\\cf1 b}c{\\b d}e}", &error);

    expect(s != nil && [[s string] isEqualToString: @"abcde"], "the text of the groups");
    if (s == nil || [s length] != 5)
        return;

    NSDictionary *b = [s attributesAtIndex: 1 effectiveRange: NULL];
    NSDictionary *c = [s attributesAtIndex: 2 effectiveRange: NULL];
    NSFontManager *fm = [NSFontManager sharedFontManager];

    expect([[b objectForKey: NSUnderlineStyleAttributeName] integerValue] == NSUnderlineStyleSingle,
           "\\ul underlines the text of its group");
    expect([b objectForKey: NSForegroundColorAttributeName] != nil, "\\cf colors the text of its group");
    expect([[c objectForKey: NSUnderlineStyleAttributeName] integerValue] == 0,
           "the underline ends with the group");
    expect([c objectForKey: NSForegroundColorAttributeName] == nil, "the color ends with the group");
    expect(([fm traitsOfFont: [s attribute: NSFontAttributeName atIndex: 3 effectiveRange: NULL]] & NSBoldFontMask) != 0,
           "\\b makes the text of its group bold");
    expect(([fm traitsOfFont: [s attribute: NSFontAttributeName atIndex: 4 effectiveRange: NULL]] & NSBoldFontMask) == 0,
           "bold ends with the group");
}

static void expectText(const char *rtf, NSString *expected, const char *what) {
    NSString *text = textOf(rtf);

    if (![text isEqualToString: expected]) {
        fprintf(stderr, "FAIL: %s: got \"%s\"\n", what, [text UTF8String]);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        testGroupsScopeFormatting();
        expectText("{\\rtf1\\ansi{\\info{\\title Title}{\\author Someone}}Body}",
                   @"Body", "the info group is not text");
        expectText("{\\rtf1\\ansi\\uc1 a\\u169\\'a9 b}",
                   @"a© b", "a \\'hh after \\u is one fallback character");
        expectText("{\\rtf1\\ansi\\uc1 a\\u8364 ?b}",
                   @"a€b", "a plain fallback character is dropped");
        expectText("{\\rtf1\\ansi\\uc2 a\\u8364\\'80\\'81b}",
                   @"a€b", "\\uc2 drops two fallback characters");
        expectText("{\\rtf1\\ansi\\uc2 a{\\u8364}bc}",
                   @"a€bc", "the fallback ends at a group boundary");
        expectText("{\\rtf1\\ansi{\\fonttbl{\\f0\\fnil;}}\\f0 Unnamed}",
                   @"Unnamed", "a font-table entry without a name");
        expectText("{\\rtf1\\ansi{\\fonttbl{\\f0\\fnil Helvetica;}}\\f7 Missing}",
                   @"Missing", "a \\f that names no entry");
        expectText("{\\rtf1\\mac\\ansicpg10000{\\upr{\\fonttbl{\\f0\\fnil\\fcharset256 Times;}}"
                   "{\\*\\ud{\\fonttbl{\\f0\\fnil\\fcharset256 Times;}}}}\\f0 Text}",
                   @"Text", "a font table in a \\upr group");
    }
    if (failures == 0)
        printf("appkit-rtf-reader-groups: OK\n");
    return failures != 0;
}
