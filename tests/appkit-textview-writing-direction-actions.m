/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Guest test: NSTextView writing-direction action methods
 * (makeBaseWritingDirection{Natural,LeftToRight,RightToLeft}: and
 * makeTextWritingDirection{Natural,LeftToRight,RightToLeft}:).
 * Ground truth for selector placement and A1-F2 comes from macOS 26.1 (P44).
 * Additional edge cases are marked as Darling's choice (unprobed).
 * No window server needed.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    fprintf(stderr, "%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSParagraphStyle *paraAt(NSTextView *tv, NSUInteger index)
{
    return [[tv textStorage] attribute: NSParagraphStyleAttributeName atIndex: index effectiveRange: NULL];
}

static NSArray *textDirAt(NSTextView *tv, NSUInteger index)
{
    return [[tv textStorage] attribute: NSWritingDirectionAttributeName atIndex: index effectiveRange: NULL];
}

static NSParagraphStyle *typingPara(NSTextView *tv)
{
    return [[tv typingAttributes] objectForKey: NSParagraphStyleAttributeName];
}

static NSArray *typingTextDir(NSTextView *tv)
{
    return [[tv typingAttributes] objectForKey: NSWritingDirectionAttributeName];
}

static BOOL isSingleIntArray(NSArray *arr, NSInteger expected)
{
    return arr != nil && [arr count] == 1 && [[arr objectAtIndex: 0] integerValue] == expected;
}

@interface VetoDelegate : NSObject <NSTextViewDelegate> {
@public
    BOOL veto;
    int calls;
    NSArray *lastRanges;
}
@end

@implementation VetoDelegate
- (void) dealloc
{
    [lastRanges release];
    [super dealloc];
}
- (BOOL) textView: (NSTextView *) tv
        shouldChangeTextInRanges: (NSArray *) ranges
               replacementStrings: (NSArray *) strings
{
    calls++;
    [lastRanges release];
    lastRanges = [ranges copy];
    return !veto;
}
@end

static void testSelectorPlacement(void)
{
    SEL sels[6] = {
        @selector(makeBaseWritingDirectionNatural:),
        @selector(makeBaseWritingDirectionLeftToRight:),
        @selector(makeBaseWritingDirectionRightToLeft:),
        @selector(makeTextWritingDirectionNatural:),
        @selector(makeTextWritingDirectionLeftToRight:),
        @selector(makeTextWritingDirectionRightToLeft:),
    };
    int i;
    for (i = 0; i < 6; i++) {
        BOOL ok = ![NSResponder instancesRespondToSelector: sels[i]] &&
                  ![NSView instancesRespondToSelector: sels[i]] &&
                  ![NSText instancesRespondToSelector: sels[i]] &&
                  [NSTextView instancesRespondToSelector: sels[i]];
        expect(ok, sel_getName(sels[i]));
    }
}

static void testRichMultiParagraph(void)
{
    NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [tv setRichText: YES];
    [tv setString: @"first\nsecond"];

    // A1: caret in p0 -> base RTL
    [tv setSelectedRange: NSMakeRange(2, 0)];
    [tv makeBaseWritingDirectionRightToLeft: nil];
    expect(paraAt(tv, 0) != nil && [paraAt(tv, 0) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(tv, 5) != nil && [paraAt(tv, 5) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(tv, 6) == nil,
           "A1: base RTL sets p0 (including newline) and leaves p1 nil");
    expect(typingPara(tv) != nil && [typingPara(tv) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           [tv baseWritingDirection] == NSWritingDirectionRightToLeft,
           "A1: typingAttributes and baseWritingDirection become RTL");

    // A2: base LTR
    [tv makeBaseWritingDirectionLeftToRight: nil];
    expect(paraAt(tv, 0) != nil && [paraAt(tv, 0) baseWritingDirection] == NSWritingDirectionLeftToRight &&
           paraAt(tv, 6) == nil &&
           typingPara(tv) != nil && [typingPara(tv) baseWritingDirection] == NSWritingDirectionLeftToRight &&
           [tv baseWritingDirection] == NSWritingDirectionLeftToRight,
           "A2: base LTR sets p0 and typingAttributes to LTR");

    // A3: base Natural (explicit natural style, not removal)
    [tv makeBaseWritingDirectionNatural: nil];
    expect(paraAt(tv, 0) != nil && [paraAt(tv, 0) baseWritingDirection] == NSWritingDirectionNatural &&
           paraAt(tv, 6) == nil &&
           typingPara(tv) != nil && [typingPara(tv) baseWritingDirection] == NSWritingDirectionNatural &&
           [tv baseWritingDirection] == NSWritingDirectionNatural,
           "A3: base Natural sets explicit natural style on p0 and typingAttributes");

    // B1: selection in p1 -> base RTL affects only p1, baseProp stays natural
    [tv setSelectedRange: NSMakeRange(7, 3)];
    [tv makeBaseWritingDirectionRightToLeft: nil];
    expect(paraAt(tv, 0) != nil && [paraAt(tv, 0) baseWritingDirection] == NSWritingDirectionNatural &&
           paraAt(tv, 6) != nil && [paraAt(tv, 6) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(tv, 11) != nil && [paraAt(tv, 11) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           typingPara(tv) != nil && [typingPara(tv) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           [tv baseWritingDirection] == NSWritingDirectionNatural,
           "B1: selection in p1 sets only p1 and typingAttributes to RTL, baseProp stays natural");

    // C1: selection (1, 3) -> text RTL
    [tv setSelectedRange: NSMakeRange(1, 3)];
    [tv makeTextWritingDirectionRightToLeft: nil];
    expect(textDirAt(tv, 0) == nil && isSingleIntArray(textDirAt(tv, 1), 1) &&
           isSingleIntArray(textDirAt(tv, 3), 1) && textDirAt(tv, 4) == nil &&
           textDirAt(tv, 6) == nil && isSingleIntArray(typingTextDir(tv), 1),
           "C1: text RTL sets [1] on selection and typingAttributes only");

    // C2: selection (1, 3) -> text LTR
    [tv makeTextWritingDirectionLeftToRight: nil];
    expect(textDirAt(tv, 0) == nil && isSingleIntArray(textDirAt(tv, 1), 0) &&
           textDirAt(tv, 4) == nil && isSingleIntArray(typingTextDir(tv), 0),
           "C2: text LTR sets [0] on selection and typingAttributes");

    // C3: selection (1, 3) -> text Natural removes attribute
    [tv makeTextWritingDirectionNatural: nil];
    expect(textDirAt(tv, 1) == nil && textDirAt(tv, 3) == nil && typingTextDir(tv) == nil,
           "C3: text Natural removes NSWritingDirectionAttributeName from selection and typingAttributes");

    // C4: caret at 0 -> text RTL leaves storage untouched and updates typingAttributes
    [tv setSelectedRange: NSMakeRange(0, 0)];
    [tv makeTextWritingDirectionRightToLeft: nil];
    expect(textDirAt(tv, 0) == nil && textDirAt(tv, 1) == nil &&
           isSingleIntArray(typingTextDir(tv), 1) &&
           [tv baseWritingDirection] == NSWritingDirectionNatural,
           "C4: caret text RTL updates typingAttributes only");

    [tv release];
}

static void testPlainEmptyAndReadOnly(void)
{
    // D1-D2: plain text (richText = NO)
    NSTextView *plain = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [plain setRichText: NO];
    [plain setString: @"first\nsecond"];
    [plain setSelectedRange: NSMakeRange(2, 0)];
    [plain makeBaseWritingDirectionRightToLeft: nil];
    expect(paraAt(plain, 0) != nil && [paraAt(plain, 0) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(plain, 6) == nil &&
           typingPara(plain) != nil && [typingPara(plain) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           [plain baseWritingDirection] == NSWritingDirectionRightToLeft,
           "D1: plain text base RTL sets only p0 and typingAttributes");

    [plain setSelectedRange: NSMakeRange(1, 3)];
    [plain makeTextWritingDirectionRightToLeft: nil];
    expect(textDirAt(plain, 0) == nil && isSingleIntArray(textDirAt(plain, 1), 1) &&
           textDirAt(plain, 4) == nil && paraAt(plain, 6) == nil &&
           typingPara(plain) != nil && [typingPara(plain) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           isSingleIntArray(typingTextDir(plain), 1) &&
           [plain baseWritingDirection] == NSWritingDirectionRightToLeft,
           "D2: plain text RTL sets only selected range and keeps base RTL in typingAttributes");
    [plain release];

    // E1-E2: empty text view
    NSTextView *empty = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [empty makeBaseWritingDirectionLeftToRight: nil];
    expect(typingPara(empty) != nil && [typingPara(empty) baseWritingDirection] == NSWritingDirectionLeftToRight &&
           typingTextDir(empty) == nil &&
           [empty baseWritingDirection] == NSWritingDirectionLeftToRight,
           "E1: empty view base LTR updates typingAttributes and baseProp");
    [empty makeTextWritingDirectionRightToLeft: nil];
    expect(typingPara(empty) != nil && [typingPara(empty) baseWritingDirection] == NSWritingDirectionLeftToRight &&
           isSingleIntArray(typingTextDir(empty), 1) &&
           [empty baseWritingDirection] == NSWritingDirectionLeftToRight,
           "E2: empty view text RTL updates typingAttributes and keeps base LTR");
    [empty release];

    // F1-F2: non-editable text view
    NSTextView *ro = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [ro setString: @"hello"];
    [ro setEditable: NO];
    [ro setSelectedRange: NSMakeRange(1, 2)];
    [ro makeBaseWritingDirectionRightToLeft: nil];
    expect(paraAt(ro, 0) == nil && typingPara(ro) == nil &&
           [ro baseWritingDirection] == NSWritingDirectionNatural,
           "F1: non-editable view ignores base writing direction");
    [ro makeTextWritingDirectionRightToLeft: nil];
    expect(textDirAt(ro, 1) == nil && typingTextDir(ro) == nil,
           "F2: non-editable view ignores text writing direction");
    [ro release];
}

// Unprobed edge cases (Darling's choice, not part of P44).
static void testEdgeCases(void)
{
    // Multi-paragraph selection sets both touched paragraphs, leaves third untouched.
    NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [tv setString: @"first\nsecond\nthird"];
    [tv setSelectedRange: NSMakeRange(2, 8)];
    [tv makeBaseWritingDirectionRightToLeft: nil];
    expect(paraAt(tv, 0) != nil && [paraAt(tv, 0) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(tv, 7) != nil && [paraAt(tv, 7) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(tv, 13) == nil,
           "edge (Darling choice): multi-paragraph selection sets p0 and p1 only");
    [tv release];

    // Coalescing overlapping/adjacent paragraph selections invokes delegate once.
    NSTextView *multi = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    VetoDelegate *multiDel = [[VetoDelegate alloc] init];
    [multi setDelegate: multiDel];
    [multi setString: @"first\nsecond\nthird"];
    [multi setSelectedRanges: [NSArray arrayWithObjects:
            [NSValue valueWithRange: NSMakeRange(7, 1)],
            [NSValue valueWithRange: NSMakeRange(1, 2)],
            [NSValue valueWithRange: NSMakeRange(2, 6)], nil]];
    [multi makeBaseWritingDirectionRightToLeft: nil];
    expect(multiDel->calls == 1 && [multiDel->lastRanges count] == 1 &&
           NSEqualRanges([[multiDel->lastRanges objectAtIndex: 0] rangeValue], NSMakeRange(0, 13)) &&
           paraAt(multi, 0) != nil && [paraAt(multi, 0) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(multi, 7) != nil && [paraAt(multi, 7) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           paraAt(multi, 13) == nil,
           "edge (Darling choice): unsorted overlapping selections coalesce into one range and one delegate call");
    [multi setDelegate: nil];
    [multiDel release];
    [multi release];

    // Caret in empty trailing paragraph after newline updates typingAttributes only (fresh view).
    NSTextView *trailing = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [trailing setString: @"first\n"];
    [trailing setSelectedRange: NSMakeRange(6, 0)];
    BOOL raised = NO;
    @try {
        [trailing makeBaseWritingDirectionRightToLeft: nil];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised && paraAt(trailing, 0) == nil &&
           typingPara(trailing) != nil && [typingPara(trailing) baseWritingDirection] == NSWritingDirectionRightToLeft,
           "edge (Darling choice): caret after trailing newline updates typingAttributes without raising");
    [trailing release];

    // Delegate veto stops both storage and typingAttributes changes.
    NSTextView *vetoView = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    VetoDelegate *delegate = [[VetoDelegate alloc] init];
    delegate->veto = YES;
    [vetoView setDelegate: delegate];
    [vetoView setString: @"hello"];
    [vetoView setSelectedRange: NSMakeRange(1, 3)];
    [vetoView makeBaseWritingDirectionLeftToRight: nil];
    expect(paraAt(vetoView, 0) == nil && typingPara(vetoView) == nil && delegate->calls == 1,
           "edge (Darling choice): delegate veto blocks base direction change");
    [vetoView makeTextWritingDirectionRightToLeft: nil];
    expect(textDirAt(vetoView, 1) == nil && typingTextDir(vetoView) == nil && delegate->calls == 2,
           "edge (Darling choice): delegate veto blocks text direction change");
    [vetoView setDelegate: nil];
    [delegate release];
    [vetoView release];

    // Non-editable empty view ignores both actions.
    NSTextView *roEmpty = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [roEmpty setEditable: NO];
    [roEmpty makeBaseWritingDirectionRightToLeft: nil];
    [roEmpty makeTextWritingDirectionRightToLeft: nil];
    expect(typingPara(roEmpty) == nil && typingTextDir(roEmpty) == nil,
           "edge (Darling choice): non-editable empty view ignores both actions");
    [roEmpty release];

    // Nil text storage updates typingAttributes without raising.
    NSTextContainer *nilContainer = nil;
    NSTextView *noStorage = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200) textContainer: nilContainer];
    raised = NO;
    @try {
        [noStorage makeBaseWritingDirectionRightToLeft: nil];
        [noStorage makeTextWritingDirectionLeftToRight: nil];
    } @catch (NSException *e) {
        raised = YES;
    }
    expect(!raised && [noStorage textStorage] == nil &&
           typingPara(noStorage) != nil && [typingPara(noStorage) baseWritingDirection] == NSWritingDirectionRightToLeft &&
           isSingleIntArray(typingTextDir(noStorage), 0),
           "edge (Darling choice): nil textStorage updates typingAttributes safely");
    [noStorage release];

    // Nil typingAttributes is handled by setBaseWritingDirection:range:.
    NSTextView *nilTyping = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
    [nilTyping setString: @"hello"];
    [nilTyping setSelectedRange: NSMakeRange(1, 2)];
    NSDictionary *nilDict = nil;
    [nilTyping setTypingAttributes: nilDict];
    [nilTyping setBaseWritingDirection: NSWritingDirectionRightToLeft range: NSMakeRange(0, 5)];
    expect(typingPara(nilTyping) != nil && [typingPara(nilTyping) baseWritingDirection] == NSWritingDirectionRightToLeft,
           "edge (Darling choice): setBaseWritingDirection:range: handles nil typingAttributes");
    [nilTyping release];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    testSelectorPlacement();
    testRichMultiParagraph();
    testPlainEmptyAndReadOnly();
    testEdgeCases();
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool drain];
    return failures ? 1 : 0;
}
