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

// Equal, or both missing.
static BOOL same(id a, id b)
{
    return a == b || [a isEqual: b];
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
            if (!same([one objectForKey: name], [other objectForKey: name]))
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

static NSTextView *plainTextView(void)
{
    return [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 180, 100)] autorelease];
}

// A view made in code has no inset; one read from a nib has {4, 4}.
static void test_inset(void)
{
    NSSize insets[] = { { 0, 0 }, { 4, 4 }, { 7, 9 } };
    for (int i = 0; i < 3; i++) {
        NSTextView *view = plainTextView();
        [view setString: @"inset"];
        [view setTextContainerInset: insets[i]];
        NSTextView *copy = copyOf(view);
        expect(NSEqualSizes([copy textContainerInset], insets[i]) &&
                       NSEqualPoints([copy textContainerOrigin], [view textContainerOrigin]),
               "the inset is kept");
    }
}

static void test_shared_data(void)
{
    NSTextView *view = plainTextView();
    [view setString: @"flags"];
    [view setImportsGraphics: YES];
    [view setUsesFontPanel: NO];
    [view setContinuousSpellCheckingEnabled: YES];
    [view setSmartInsertDeleteEnabled: NO];
    [view setAllowsUndo: YES];
    [view setUsesFindBar: YES];
    [view setDrawsBackground: NO];
    [view setAutomaticQuoteSubstitutionEnabled: YES];
    [view setAutomaticLinkDetectionEnabled: YES];
    [view setIncrementalSearchingEnabled: YES];
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setLineSpacing: 5];
    [view setDefaultParagraphStyle: style];
    [view setSelectedTextAttributes: @{ NSForegroundColorAttributeName : [NSColor redColor] }];

    NSTextView *copy = copyOf(view);
    compare(view, copy);
    expect([copy importsGraphics] && ![copy usesFontPanel] && [copy isContinuousSpellCheckingEnabled] &&
                   ![copy smartInsertDeleteEnabled] && [copy allowsUndo] && [copy usesFindBar] && ![copy drawsBackground] &&
                   [copy isAutomaticQuoteSubstitutionEnabled] && [copy isAutomaticLinkDetectionEnabled] &&
                   [copy isIncrementalSearchingEnabled],
           "settings of the shared data");
    expect(same([copy defaultParagraphStyle], style), "default paragraph style");
    expect(same([copy selectedTextAttributes], [view selectedTextAttributes]), "selected text attributes");
}

static void test_empty_view_with_typing_attributes(void)
{
    NSTextView *view = plainTextView();
    [view setFont: [NSFont boldSystemFontOfSize: 18]];
    [view setTextColor: [NSColor redColor]];
    NSMutableDictionary *typing = [NSMutableDictionary dictionaryWithDictionary: [view typingAttributes]];
    [typing setObject: @(NSUnderlineStyleSingle) forKey: NSUnderlineStyleAttributeName];
    [typing setObject: [NSColor redColor] forKey: NSForegroundColorAttributeName];
    [view setTypingAttributes: typing];

    NSTextView *copy = copyOf(view);
    expect([[[copy font] fontName] isEqual: [[view font] fontName]] && [[copy font] pointSize] == 18, "empty view: font");
    expect(same([copy textColor], [view textColor]), "empty view: color");
    expect([[[copy typingAttributes] objectForKey: NSUnderlineStyleAttributeName] isEqual: @(NSUnderlineStyleSingle)] &&
                   same([[copy typingAttributes] objectForKey: NSForegroundColorAttributeName], [NSColor redColor]),
           "empty view: typing attributes");
}

static void test_text_without_color(void)
{
    NSTextView *view = plainTextView();
    [[view textStorage] setAttributedString: [[[NSAttributedString alloc]
            initWithString: @"no color" attributes: @{ NSFontAttributeName : [NSFont userFontOfSize: 11] }] autorelease]];
    NSTextView *copy = copyOf(view);
    expect([[copy textStorage] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] == nil,
           "text without a color gains none");
}

@interface Delegate : NSObject <NSCoding, NSTextViewDelegate>
@end
@implementation Delegate
- (void) encodeWithCoder: (NSCoder *) coder
{
}
- (instancetype) initWithCoder: (NSCoder *) coder
{
    return [self init];
}
@end

static void test_delegate(void)
{
    NSTextView *view = plainTextView();
    Delegate *delegate = [[[Delegate alloc] init] autorelease];
    [view setDelegate: delegate];
    expect([copyOf(view) delegate] == nil, "a delegate alone is not archived");

    NSData *data = [NSKeyedArchiver archivedDataWithRootObject: @[ scrollViewAround(view), delegate ]];
    NSArray *copy = [NSKeyedUnarchiver unarchiveObjectWithData: data];
    expect([(NSTextView *) [[copy objectAtIndex: 0] documentView] delegate] == [copy objectAtIndex: 1],
           "a delegate that is archived anyway is connected");
}

@interface Raising : NSObject <NSCoding>
@end
@implementation Raising
- (void) encodeWithCoder: (NSCoder *) coder
{
}
- (instancetype) initWithCoder: (NSCoder *) coder
{
    [NSException raise: NSGenericException format: @"no value"];
    return nil;
}
@end

static void test_xml_archive_with_a_raising_value(void)
{
    NSTextView *view = plainTextView();
    [view setString: @"kept"];
    [[view textStorage] addAttribute: @"Custom" value: [[[Raising alloc] init] autorelease] range: NSMakeRange(0, 4)];
    [view setTextContainerInset: NSMakeSize(7, 9)];

    NSMutableData *data = [NSMutableData data];
    NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
    [archiver setOutputFormat: NSPropertyListXMLFormat_v1_0];
    [archiver encodeObject: scrollViewAround(view) forKey: @"root"];
    [archiver finishEncoding];
    NSTextView *copy = [(NSScrollView *) [NSKeyedUnarchiver unarchiveObjectWithData: data] documentView];
    expect([[copy string] isEqual: @"kept"] && NSEqualSizes([copy textContainerInset], NSMakeSize(7, 9)),
           "the view loads around a value that raises");
}

// As while a control is edited: the editor, in a clip view, has the control as its delegate.
static void test_field_editor(void)
{
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];
    NSTextView *editor = plainTextView();
    [editor setFieldEditor: YES];
    [editor setDelegate: (id) field];
    NSClipView *clip = [[[NSClipView alloc] initWithFrame: [field bounds]] autorelease];
    [clip setDocumentView: editor];
    [field addSubview: clip];

    NSTextField *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: field]];
    expect(copy != nil && [[copy subviews] count] == 0, "the field editor is not archived");
    expect([[field subviews] count] == 1, "and stays in the original");
}

// A text view that is in field editor mode for good, in a view that is its delegate but no control.
static void test_permanent_field_editor(void)
{
    NSView *holder = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 120)] autorelease];
    NSTextView *view = plainTextView();
    [view setFieldEditor: YES];
    [view setDelegate: (id) holder];
    [view setString: @"stays"];
    [holder addSubview: view];

    NSView *copy = [NSKeyedUnarchiver unarchiveObjectWithData: [NSKeyedArchiver archivedDataWithRootObject: holder]];
    expect([[copy subviews] count] == 1 && [[(NSTextView *) [[copy subviews] objectAtIndex: 0] string] isEqual: @"stays"],
           "a permanent text view in field editor mode is kept");
}

static void test_raising_typing_attribute(void)
{
    NSTextView *view = plainTextView();
    [view setTypingAttributes: @{ @"Custom" : [[[Raising alloc] init] autorelease] }];
    for (int xml = 0; xml < 2; xml++) {
        NSMutableData *data = [NSMutableData data];
        NSKeyedArchiver *archiver = [[[NSKeyedArchiver alloc] initForWritingWithMutableData: data] autorelease];
        [archiver setOutputFormat: xml ? NSPropertyListXMLFormat_v1_0 : NSPropertyListBinaryFormat_v1_0];
        [archiver encodeObject: scrollViewAround(view) forKey: @"root"];
        [archiver finishEncoding];
        NSTextView *copy = [(NSScrollView *) [NSKeyedUnarchiver unarchiveObjectWithData: data] documentView];
        expect(copy != nil && [[copy typingAttributes] objectForKey: @"Custom"] == nil &&
                       [[copy typingAttributes] objectForKey: NSFontAttributeName] != nil,
               "a typing attribute that raises does not fail the copy");
    }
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
        run(test_inset, "test_inset raised");
        run(test_shared_data, "test_shared_data raised");
        run(test_empty_view_with_typing_attributes, "test_empty_view_with_typing_attributes raised");
        run(test_text_without_color, "test_text_without_color raised");
        run(test_delegate, "test_delegate raised");
        run(test_xml_archive_with_a_raising_value, "test_xml_archive_with_a_raising_value raised");
        run(test_field_editor, "test_field_editor raised");
        run(test_permanent_field_editor, "test_permanent_field_editor raised");
        run(test_raising_typing_attribute, "test_raising_typing_attribute raised");
        if (failures)
            printf("FAILED %d\n", failures);
        else
            printf("ALL PASSED\n");
    }
    return failures != 0;
}
