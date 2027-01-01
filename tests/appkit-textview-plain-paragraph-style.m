/*
 * Guest test: the paragraph style of the typing attributes holds for everything that is typed next, in a plain text view as in
 * a rich one: for the following lines, for the paragraph after a Return and after the text was taken away. The typing
 * attributes follow the text at the selection, and an emptied view keeps the ones it had. A plain text view made a new
 * paragraph style with each change of the selection, which kept only the alignment and the base writing direction, so the
 * line height and the line spacing were gone after the first character.
 * From the documentation of -[NSTextView typingAttributes] and NSParagraphStyle; its checks pass on macOS 26.7.3.
 * Needs a window server (for the colors), no window.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, NSString *what)
{
    fprintf(stderr, "%s %s\n", ok ? "PASS" : "FAIL", [what UTF8String]);
    if (!ok)
        failures++;
}

static void type(NSTextView *view, NSString *text)
{
    for (NSUInteger i = 0; i < [text length]; i++)
        [view insertText: [text substringWithRange: NSMakeRange(i, 1)] replacementRange: NSMakeRange(NSNotFound, 0)];
}

// The distance of each line from the one above it.
static NSArray *distances(NSTextView *view)
{
    NSLayoutManager *manager = [view layoutManager];
    [manager ensureLayoutForTextContainer: [view textContainer]];
    NSMutableArray *result = [NSMutableArray array];
    CGFloat previous = 0;
    NSRange line;
    for (NSUInteger glyph = 0; glyph < [manager numberOfGlyphs]; glyph = NSMaxRange(line)) {
        CGFloat y = [manager lineFragmentRectForGlyphAtIndex: glyph effectiveRange: &line].origin.y;
        if (line.length == 0)
            break;
        if (glyph > 0)
            [result addObject: [NSNumber numberWithDouble: y - previous]];
        previous = y;
    }
    return result;
}

static void typeAndCheck(NSTextView *view, CGFloat distance, NSString *what)
{
    // Two lines, a Return, two lines.
    type(view, @"a small picture of a house and a tree\nand a second paragraph of two lines");
    NSArray *lines = distances(view);
    BOOL ok = [lines count] >= 3;
    for (NSNumber *line in lines)
        if ([line doubleValue] != distance)
            ok = NO;
    expect(ok, [NSString stringWithFormat: @"%@: the lines are %g apart (%@)", what, distance,
                                           [lines componentsJoinedByString: @" "]]);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSFont *font = [NSFont systemFontOfSize: 13];
        CGFloat natural = [[[[NSLayoutManager alloc] init] autorelease] defaultLineHeightForFont: font];
        NSArray *ways = [NSArray arrayWithObjects: @"setString: with nothing", @"emptying the storage", @"insertText: over everything", nil];

        for (int rich = 0; rich < 2; rich++)
            for (int spaced = 0; spaced < 2; spaced++) {
                NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
                CGFloat distance = natural + 4;
                if (spaced) {
                    [style setLineSpacing: 4];
                } else {
                    [style setMinimumLineHeight: distance];
                    [style setMaximumLineHeight: distance];
                }
                for (NSUInteger way = 0; way < [ways count]; way++) {
                    NSString *what = [NSString stringWithFormat: @"%s text, line %s", rich ? "rich" : "plain",
                                                                 spaced ? "spacing" : "height"];
                    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 150, 200)] autorelease];
                    [view setRichText: rich];
                    [view setFont: font];
                    [view setTypingAttributes: [NSDictionary dictionaryWithObjectsAndKeys: font, NSFontAttributeName, style,
                                                                                           NSParagraphStyleAttributeName, nil]];
                    typeAndCheck(view, distance, [what stringByAppendingString: @", new view"]);

                    NSRange all = NSMakeRange(0, [[view string] length]);
                    if (way == 0)
                        [view setString: @""];
                    else if (way == 1)
                        [[view textStorage] setAttributedString: [[[NSAttributedString alloc] init] autorelease]];
                    else
                        [view insertText: @"" replacementRange: all];
                    typeAndCheck(view, distance, [NSString stringWithFormat: @"%@, after %@", what, [ways objectAtIndex: way]]);
                }
            }

        // The rest of the style stays too, and the alignment is still the view's.
        NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 150, 200)] autorelease];
        [view setRichText: NO];
        NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
        [style setHeadIndent: 12];
        [style setParagraphSpacing: 3];
        [style setBaseWritingDirection: NSWritingDirectionRightToLeft];
        [view setTypingAttributes: [NSDictionary dictionaryWithObjectsAndKeys: font, NSFontAttributeName, style,
                                                                               NSParagraphStyleAttributeName, nil]];
        type(view, @"ab");
        [view setAlignment: NSCenterTextAlignment];
        type(view, @"c");
        NSParagraphStyle *typed = [[view typingAttributes] objectForKey: NSParagraphStyleAttributeName];
        expect([typed headIndent] == 12 && [typed paragraphSpacing] == 3, @"indent and paragraph spacing stay");
        expect([typed baseWritingDirection] == NSWritingDirectionRightToLeft, @"the writing direction stays");
        expect([typed alignment] == NSCenterTextAlignment, @"the alignment is the one set for the view");

        // For text without a paragraph style of its own the view keeps the one it had (macOS 26.7.3).
        [[view textStorage] setAttributedString: [[[NSAttributedString alloc] initWithString: @"xyz"] autorelease]];
        [view setSelectedRange: NSMakeRange(1, 0)];
        typed = [[view typingAttributes] objectForKey: NSParagraphStyleAttributeName];
        expect([typed headIndent] == 12 && [typed paragraphSpacing] == 3, @"text without a style keeps the view's one");
    }
    fprintf(stderr, "%s\n", failures ? "FAILED" : "PASSED");
    return failures != 0;
}
