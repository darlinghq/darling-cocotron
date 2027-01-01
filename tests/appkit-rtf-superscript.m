// CFLAGS: -framework AppKit
//
// Superscript levels and baseline offsets in RTF. The expectations come from observing macOS 26 (black-box): \super and \sub take the
// level as their number, \up and \dn half points, 6 points without a number; \nosupersub ends only the first two, \plain all.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, NSAttributedString *text, NSUInteger index, id level, id offset) {
    NSDictionary *found = index < [text length] ? [text attributesAtIndex: index effectiveRange: NULL] : nil;
    id foundLevel = [found objectForKey: NSSuperscriptAttributeName], foundOffset = [found objectForKey: NSBaselineOffsetAttributeName];
    if (found != nil && (foundLevel == level || [foundLevel isEqual: level]) && (foundOffset == offset || [foundOffset isEqual: offset]))
        return;
    failures++;
    printf("FAIL %s, character %lu: level %s and offset %s, expected %s and %s\n", what, (unsigned long) index, [[foundLevel description] UTF8String],
           [[foundOffset description] UTF8String], [[level description] UTF8String], [[offset description] UTF8String]);
}

// Reads the letters a, b and c, and checks b and c.
static void reads(const char *body, id level, id offset, id nextLevel, id nextOffset) {
    NSString *rtf = [NSString stringWithFormat: @"{\\rtf1\\ansi{\\fonttbl{\\f0 Helvetica;}}\\f0\\fs40 %s}", body];
    NSAttributedString *text = [[[NSAttributedString alloc] initWithRTF: [rtf dataUsingEncoding: NSASCIIStringEncoding]
                                                     documentAttributes: NULL] autorelease];
    expect(body, text, 0, nil, nil);
    expect(body, text, 1, level, offset);
    expect(body, text, 2, nextLevel, nextOffset);
}

static void writes(const char *what, id level, id offset, id offsetBack) {
    NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString: @"abc"
            attributes: [NSDictionary dictionaryWithObject: [NSFont fontWithName: @"Helvetica" size: 20] forKey: NSFontAttributeName]] autorelease];
    if (level != nil)
        [text addAttribute: NSSuperscriptAttributeName value: level range: NSMakeRange(1, 1)];
    if (offset != nil)
        [text addAttribute: NSBaselineOffsetAttributeName value: offset range: NSMakeRange(1, 1)];
    NSData *data = [text RTFFromRange: NSMakeRange(0, 3) documentAttributes: [NSDictionary dictionary]];
    NSAttributedString *back = [[[NSAttributedString alloc] initWithRTF: data documentAttributes: NULL] autorelease];
    expect(what, back, 0, nil, nil);
    expect(what, back, 1, level, offsetBack);
    expect(what, back, 2, nil, nil);
}

int main(void) {
    @autoreleasepool {
        reads("a{\\super b}c", @1, nil, nil, nil);
        reads("a{\\sub b}c", @-1, nil, nil, nil);
        reads("a\\super2 b\\nosupersub c", @2, nil, nil, nil);
        reads("a\\super b\\sub c", @1, nil, @-1, nil);
        reads("a\\super b\\super0 c", @1, nil, @0, nil);
        reads("a{\\super-1 b}c", @-1, nil, nil, nil);
        reads("a\\super b\\plain c", @1, nil, nil, nil);
        reads("a{\\up6 b}c", nil, @3, nil, nil);
        reads("a{\\up5 b}c", nil, @2.5, nil, nil);
        reads("a{\\up b}c", nil, @6, nil, nil);
        reads("a{\\dn6 b}c", nil, @-3, nil, nil);
        reads("a{\\dn b}c", nil, @-6, nil, nil);
        reads("a\\up10 b\\up0 c", nil, @5, nil, nil);
        reads("a\\up10 b\\dn0 c", nil, @5, nil, nil);
        reads("a\\up10 b\\dn4 c", nil, @5, nil, @-2);
        reads("a\\up10 b\\nosupersub c", nil, @5, nil, @5);
        reads("a\\up10 b\\plain c", nil, @5, nil, nil);
        reads("a{\\up10\\super b}c", @1, @5, nil, nil);
        reads("a\\up6 b\\up- c", nil, @3, nil, @6);
        reads("a{\\super- b}c", @1, nil, nil, nil);

        writes("superscript", @1, nil, nil);
        writes("subscript", @-1, nil, nil);
        writes("second superscript", @2, nil, nil);
        writes("second subscript", @-2, nil, nil);
        writes("raised", nil, @5, @5);
        writes("lowered", nil, @-5, @-5);
        writes("raised by a fraction", nil, @2.3, @2);
        writes("lowered by a fraction", nil, @-2.3, @-2.5);
        writes("raised by half a point", nil, @2.5, @2.5);
        writes("raised superscript", @1, @5, @5);
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
