/*
Regression test for -[NSAttributedString rangeOfTextList:atIndex:] and
-[NSAttributedString itemNumberInTextList:atIndex:], pinned to macOS 26.7.3 and 10.14.4
black-box behavior (26.1.0 for the rest).
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

static NSAttributedString *lineWithLists(NSString *text, NSArray *lists) {
    NSMutableParagraphStyle *ps =
            [[[NSParagraphStyle defaultParagraphStyle] mutableCopy] autorelease];
    [ps setTextLists: lists];
    NSDictionary *attrs =
            [NSDictionary dictionaryWithObject: ps forKey: NSParagraphStyleAttributeName];
    return [[[NSAttributedString alloc] initWithString: text attributes: attrs] autorelease];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];

    NSTextList *listA = [[[NSTextList alloc] initWithMarkerFormat: @"{decimal}." options: 0] autorelease];
    NSTextList *listAStart5 = [[[NSTextList alloc] initWithMarkerFormat: @"{decimal}." options: 0] autorelease];
    [listAStart5 setStartingItemNumber: 5];
    NSTextList *listA2 = [[[NSTextList alloc] initWithMarkerFormat: @"{decimal}." options: 0] autorelease];
    NSTextList *listB = [[[NSTextList alloc] initWithMarkerFormat: @"{disc}" options: 0] autorelease];
    NSTextList *listC = [[[NSTextList alloc] initWithMarkerFormat: @"{hyphen}" options: 0] autorelease];

    NSMutableAttributedString *s = [[[NSMutableAttributedString alloc] init] autorelease];
    [s appendAttributedString: [[[NSAttributedString alloc] initWithString: @"plain\n"] autorelease]];             // 0..6
    [s appendAttributedString: lineWithLists(@"item1\n", [NSArray arrayWithObject: listA])];                      // 6..12
    [s appendAttributedString: lineWithLists(@"item2\n", [NSArray arrayWithObject: listA])];                      // 12..18
    [s appendAttributedString: lineWithLists(@"mid\n", [NSArray array])];                                         // 18..22
    [s appendAttributedString: lineWithLists(@"item3\n", [NSArray arrayWithObject: listA])];                      // 22..28
    [s appendAttributedString: lineWithLists(@"sepA2\n", [NSArray arrayWithObject: listA2])];                     // 28..34
    [s appendAttributedString: lineWithLists(@"nested1\n", [NSArray arrayWithObjects: listA, listB, nil])];       // 34..42
    [s appendAttributedString: lineWithLists(@"nested2\n", [NSArray arrayWithObjects: listA, listB, nil])];       // 42..50
    [s appendAttributedString: lineWithLists(@"outerAfter\n", [NSArray arrayWithObject: listA])];                 // 50..61
    [s appendAttributedString: lineWithLists(@"start5a\n", [NSArray arrayWithObject: listAStart5])];              // 61..69
    [s appendAttributedString: lineWithLists(@"start5b\n", [NSArray arrayWithObject: listAStart5])];              // 69..77
    // Final Unicode paragraph without trailing newline.
    [s appendAttributedString: lineWithLists(@"\u2022 tail", [NSArray arrayWithObject: listC])];                  // 77..83

    // Outside list (default nil textLists) returns 0 and {NSNotFound, 0}.
    expect([s itemNumberInTextList: listA atIndex: 0] == 0, "plain paragraph itemNumber is 0");
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: 0], NSMakeRange(NSNotFound, 0)),
           "plain paragraph range is {NSNotFound, 0}");

    // Contiguous run of listA at 6..18.
    expect([s itemNumberInTextList: listA atIndex: 6] == 1, "first listA item is 1");
    expect([s itemNumberInTextList: listA atIndex: 8] == 1, "mid-line listA item is still 1");
    expect([s itemNumberInTextList: listA atIndex: 12] == 2, "second listA item is 2");
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: 8], NSMakeRange(6, 12)),
           "contiguous listA run spans {6, 12}");

    // Gap (empty textLists array) resets numbering and starts a separate range.
    expect([s itemNumberInTextList: listA atIndex: 18] == 0, "gap paragraph itemNumber is 0");
    expect([s itemNumberInTextList: listA atIndex: 22] == 1, "listA after gap resets to 1");
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: 22], NSMakeRange(22, 6)),
           "listA after gap has isolated range {22, 6}");

    // Separate NSTextList instance with identical format is distinct by identity.
    expect([s itemNumberInTextList: listA atIndex: 28] == 0, "listA at listA2 returns 0");
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: 28], NSMakeRange(NSNotFound, 0)),
           "listA at listA2 range is {NSNotFound, 0}");
    expect([s itemNumberInTextList: listA2 atIndex: 28] == 1, "listA2 itemNumber at 28 is 1");
    expect(NSEqualRanges([s rangeOfTextList: listA2 atIndex: 28], NSMakeRange(28, 6)),
           "listA2 range is {28, 6}");

    // Nested list: outer listA spans {34, 27}, inner items yield 0 for listA and 1..2 for listB,
    // and resuming outer listA at index 50 yields itemNumber 1 (skipping nested items).
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: 34], NSMakeRange(34, 27)),
           "nested outer listA range spans {34, 27}");
    expect([s itemNumberInTextList: listA atIndex: 34] == 0,
           "nested outer listA itemNumber at inner item is 0");
    expect([s itemNumberInTextList: listB atIndex: 34] == 1, "nested inner listB item 1");
    expect([s itemNumberInTextList: listB atIndex: 42] == 2, "nested inner listB item 2");
    expect(NSEqualRanges([s rangeOfTextList: listB atIndex: 42], NSMakeRange(34, 16)),
           "nested inner listB range is {34, 16}");
    expect([s itemNumberInTextList: listA atIndex: 50] == 1,
           "resumed outer listA item after nested listB skips nested items");

    // startingItemNumber does not shift itemNumberInTextList:atIndex:.
    expect([s itemNumberInTextList: listAStart5 atIndex: 61] == 1,
           "startingItemNumber=5 first itemNumber is 1");
    expect([s itemNumberInTextList: listAStart5 atIndex: 69] == 2,
           "startingItemNumber=5 second itemNumber is 2");
    expect(NSEqualRanges([s rangeOfTextList: listAStart5 atIndex: 61], NSMakeRange(61, 16)),
           "startingItemNumber=5 range is {61, 16}");

    // Non-newline-terminated Unicode trailing paragraph does not read past end.
    expect([s itemNumberInTextList: listC atIndex: 77] == 1, "trailing Unicode listC itemNumber is 1");
    expect(NSEqualRanges([s rangeOfTextList: listC atIndex: 77], NSMakeRange(77, 6)),
           "trailing Unicode listC range matches end of string");

    // Edge cases: empty string, length, out-of-bounds, nil list.
    NSAttributedString *empty = [[[NSAttributedString alloc] initWithString: @""] autorelease];
    expect([empty itemNumberInTextList: listA atIndex: 0] == 0, "empty itemNumber is 0");
    expect(NSEqualRanges([empty rangeOfTextList: listA atIndex: 0], NSMakeRange(NSNotFound, 0)),
           "empty range is {NSNotFound, 0}");
    // test_quirk_item_number_index_beyond_the_string_raises: itemNumber raises for an index at or beyond the end of a
    // non-empty string (macOS 26.7.3 and 10.14.4), while rangeOfTextList: answers not found
    // (26.7.3; 10.14.4 raises there too, the answer that does not raise is kept).
    BOOL raisedAtLength = NO, raisedBeyond = NO;
    @try { (void) [s itemNumberInTextList: listA atIndex: [s length]]; } @catch (NSException *e) {
        raisedAtLength = [[e name] isEqualToString: NSRangeException];
    }
    @try { (void) [s itemNumberInTextList: listA atIndex: [s length] + 5]; } @catch (NSException *e) {
        raisedBeyond = [[e name] isEqualToString: NSRangeException];
    }
    expect(raisedAtLength, "index == length itemNumber raises NSRangeException");
    expect(raisedBeyond, "index > length itemNumber raises NSRangeException");
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: [s length]], NSMakeRange(NSNotFound, 0)),
           "index == length range is {NSNotFound, 0}");
    expect(NSEqualRanges([s rangeOfTextList: listA atIndex: [s length] + 5], NSMakeRange(NSNotFound, 0)),
           "index > length range is {NSNotFound, 0}");
    expect([s itemNumberInTextList: nil atIndex: 6] == 0, "nil list itemNumber is 0");
    expect(NSEqualRanges([s rangeOfTextList: nil atIndex: 6], NSMakeRange(NSNotFound, 0)),
           "nil list range is {NSNotFound, 0}");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
