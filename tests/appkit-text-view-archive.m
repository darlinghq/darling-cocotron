// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2027 Cristian Magherusan-Stanciu
//
// A text view in a scroll view keeps its text, attributes and settings through a keyed archive round trip, as when an
// app copies views that way. Needs the keyed archiving of UIFoundation's text system.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
    if (!ok)
        failures++;
}

static NSScrollView *scrollViewAround(NSTextView *view)
{
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 120)] autorelease];
    [scroll setDocumentView: view];
    return scroll;
}

static NSTextView *copyOf(NSTextView *view)
{
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: scrollViewAround(view)];
    return [(NSScrollView *) [NSKeyedUnarchiver unarchiveObjectWithData: data] documentView];
}

// Whether every index has the same font (by name and size), color and paragraph style.
static BOOL sameAttributes(NSTextStorage *a, NSTextStorage *b)
{
    if ([a length] != [b length])
        return NO;
    for (NSUInteger i = 0; i < [a length]; i++) {
        NSDictionary *one = [a attributesAtIndex: i effectiveRange: NULL];
        NSDictionary *other = [b attributesAtIndex: i effectiveRange: NULL];
        NSFont *font = [one objectForKey: NSFontAttributeName], *copy = [other objectForKey: NSFontAttributeName];
        if (![[font fontName] isEqual: [copy fontName]] || [font pointSize] != [copy pointSize])
            return NO;
        for (NSString *name in @[ NSForegroundColorAttributeName, NSParagraphStyleAttributeName ]) {
            id value = [one objectForKey: name];
            if (value != nil && ![value isEqual: [other objectForKey: name]])
                return NO;
        }
    }
    return YES;
}

static void compare(NSTextView *view, NSTextView *copy)
{
    expect(copy != nil && copy != view, "the scroll view has a copied text view");
    expect([[copy string] isEqualToString: [view string]], "text");
    expect(sameAttributes([view textStorage], [copy textStorage]), "fonts, colors and paragraph styles");
    expect([copy isEditable] == [view isEditable] && [copy isSelectable] == [view isSelectable] &&
                   [copy isRichText] == [view isRichText],
           "editable, selectable and rich text");
    expect(NSEqualSizes([copy frame].size, [view frame].size) &&
                   [[copy textContainer] containerSize].width == [[view textContainer] containerSize].width,
           "view and container size");
    expect([[copy textContainer] widthTracksTextView] == [[view textContainer] widthTracksTextView] &&
                   [[copy textContainer] heightTracksTextView] == [[view textContainer] heightTracksTextView] &&
                   [copy isHorizontallyResizable] == [view isHorizontallyResizable] &&
                   [copy isVerticallyResizable] == [view isVerticallyResizable],
           "tracking and resizing");
    expect([[copy textContainer] textView] == copy && [[copy layoutManager] textStorage] == [copy textStorage],
           "the copied text network is connected");
}

static void test_styled_text(void)
{
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 180, 100)] autorelease];
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setAlignment: NSTextAlignmentCenter];
    NSDictionary *title = @{
        NSFontAttributeName : [NSFont boldSystemFontOfSize: 18],
        NSForegroundColorAttributeName : [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1],
        NSParagraphStyleAttributeName : style,
    };
    NSDictionary *body = @{ NSFontAttributeName : [NSFont userFontOfSize: 11] };
    NSMutableAttributedString *text =
            [[[NSMutableAttributedString alloc] initWithString: @"Title\n" attributes: title] autorelease];
    [text appendAttributedString: [[[NSAttributedString alloc] initWithString: @"body" attributes: body] autorelease]];
    [[view textStorage] setAttributedString: text];
    [view setEditable: NO];

    NSTextView *copy = copyOf(view);
    compare(view, copy);
    expect([[[copy font] fontName] isEqual: [[NSFont boldSystemFontOfSize: 18] fontName]] && [[copy font] pointSize] == 18,
           "the view's font is the one at the start of the text");
}

static void test_empty_plain_view(void)
{
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 180, 100)] autorelease];
    [view setRichText: NO];
    [view setSelectable: NO];

    NSTextView *copy = copyOf(view);
    compare(view, copy);
    expect([[copy typingAttributes] objectForKey: NSFontAttributeName] != nil &&
                   [[copy typingAttributes] objectForKey: NSForegroundColorAttributeName] != nil,
           "an empty view has a font and a color to type with");
}

static void run(void (*test)(void), const char *name)
{
    @autoreleasepool {
        @try {
            test();
        } @catch (NSException *exception) {
            printf("  %s\n", [[exception description] UTF8String]);
            expect(NO, name);
        }
    }
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        run(test_styled_text, "test_styled_text raised");
        run(test_empty_plain_view, "test_empty_plain_view raised");
        if (failures)
            printf("FAILED %d\n", failures);
        else
            printf("ALL PASSED\n");
    }
    return failures != 0;
}
