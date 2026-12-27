// CFLAGS: -framework AppKit
//
// Strikethrough in RTF. The expectations come from observing macOS 26 (black-box): \strike and \striked set a single and a double line,
// either with 0 ends both and their color, and so does \plain; \strikec names a color of the table, and nothing outside it.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

// The style, 0 for none, and whether there is a color, which has to be red.
static void expect(const char *what, NSAttributedString *text, NSUInteger index, NSInteger style, BOOL red) {
    NSDictionary *found = index < [text length] ? [text attributesAtIndex: index effectiveRange: NULL] : nil;
    NSNumber *foundStyle = [found objectForKey: NSStrikethroughStyleAttributeName];
    NSColor *color = [[found objectForKey: NSStrikethroughColorAttributeName] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    BOOL colorFits = red ? [color redComponent] > 0.9 && [color greenComponent] < 0.3 : color == nil;
    if (found != nil && (style == 0 ? foundStyle == nil : [foundStyle integerValue] == style) && colorFits)
        return;
    failures++;
    printf("FAIL %s, character %lu: style %ld and color %s, expected %ld and %s\n", what, (unsigned long) index, (long) [foundStyle integerValue],
           color == nil ? "none" : [[color description] UTF8String], (long) style, red ? "red" : "none");
}

static void reads(const char *body, NSInteger style, BOOL red, NSInteger nextStyle, BOOL nextRed) {
    NSString *rtf = [NSString stringWithFormat: @"{\\rtf1\\ansi{\\fonttbl{\\f0 Helvetica;}}{\\colortbl;\\red255\\green0\\blue0;}\\f0\\fs40 %s}", body];
    NSAttributedString *text = [[[NSAttributedString alloc] initWithRTF: [rtf dataUsingEncoding: NSASCIIStringEncoding]
                                                     documentAttributes: NULL] autorelease];
    expect(body, text, 0, 0, NO);
    expect(body, text, 1, style, red);
    expect(body, text, 2, nextStyle, nextRed);
}

static void writes(const char *what, NSInteger style, NSInteger nextStyle, BOOL red) {
    NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString: @"abcd"
            attributes: [NSDictionary dictionaryWithObject: [NSFont fontWithName: @"Helvetica" size: 20] forKey: NSFontAttributeName]] autorelease];
    [text addAttribute: NSStrikethroughStyleAttributeName value: [NSNumber numberWithInteger: style] range: NSMakeRange(1, 1)];
    if (red)
        [text addAttribute: NSStrikethroughColorAttributeName value: [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1]
                     range: NSMakeRange(1, 1)];
    if (nextStyle != 0)
        [text addAttribute: NSStrikethroughStyleAttributeName value: [NSNumber numberWithInteger: nextStyle] range: NSMakeRange(2, 1)];
    NSData *data = [text RTFFromRange: NSMakeRange(0, 4) documentAttributes: [NSDictionary dictionary]];
    NSMutableAttributedString *back = [[[NSMutableAttributedString alloc] initWithRTF: data documentAttributes: NULL] autorelease];
    // macOS gives a line without a color the first color of the table; only the red one counts here.
    for (NSUInteger i = 0; i < [back length]; i++) {
        NSColor *color = [[back attribute: NSStrikethroughColorAttributeName atIndex: i effectiveRange: NULL]
                colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if (color != nil && [color redComponent] < 0.1)
            [back removeAttribute: NSStrikethroughColorAttributeName range: NSMakeRange(i, 1)];
    }
    expect(what, back, 0, 0, NO);
    expect(what, back, 1, style, red);
    expect(what, back, 2, nextStyle, NO);
    expect(what, back, 3, 0, NO);
}

int main(void) {
    @autoreleasepool {
        NSInteger one = NSUnderlineStyleSingle, two = NSUnderlineStyleDouble;
        reads("a{\\strike b}c", one, NO, 0, NO);
        reads("a\\strike b\\strike0 c", one, NO, 0, NO);
        reads("a{\\striked b}c", two, NO, 0, NO);
        reads("a\\striked1 b\\striked0 c", two, NO, 0, NO);
        reads("a\\strike b\\striked0 c", one, NO, 0, NO);
        reads("a{\\striked1\\strike b}c", one, NO, 0, NO);
        reads("a\\strike\\strikec1 b\\strike0 c", one, YES, 0, NO);
        reads("a\\striked1\\strikec1 b\\striked0 c", two, YES, 0, NO);
        reads("a\\strike\\strikec1 b\\strike0 \\strike c", one, YES, one, NO);
        reads("a\\strike\\strikec1 b\\plain c", one, YES, 0, NO);
        reads("a\\strike b\\ulnone c", one, NO, one, NO);
        reads("a{\\strike\\strikec2 b}c", one, NO, 0, NO);
        reads("a{\\strike\\strikec9 b}c", one, NO, 0, NO);
        reads("a{\\strike- b}c", one, NO, 0, NO);

        writes("single", one, 0, NO);
        writes("double", two, 0, NO);
        writes("single, then double", one, two, NO);
        writes("red", one, 0, YES);
        writes("red, then without a color", one, one, YES);
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
