// NSAttributedString -lineBreakBeforeIndex:withinRange: returns the latest
// valid line-break index <= index inside range (after whitespace/newline/hyphen,
// skipping non-breaking spaces and not splitting CRLF), or NSNotFound when none exists.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

static NSAttributedString *attrStr(NSString *s) {
    return [[[NSAttributedString alloc] initWithString: s] autorelease];
}

int main(void) {
    @autoreleasepool {
        // Basic word break
        NSAttributedString *s = attrStr(@"hello world test");
        NSRange full = NSMakeRange(0, [s length]);
        CHECK([s lineBreakBeforeIndex: 8 withinRange: full] == 6, "break inside 'world' returns start of 'world'");
        CHECK([s lineBreakBeforeIndex: 6 withinRange: full] == 6, "break at start of 'world' returns 6");
        CHECK([s lineBreakBeforeIndex: 14 withinRange: full] == 12, "break inside 'test' returns start of 'test'");
        CHECK([s lineBreakBeforeIndex: 4 withinRange: full] == NSNotFound, "no break inside first word");

        // Whitespace run breaks after the space preceding index
        NSAttributedString *ws = attrStr(@"foo  bar");
        CHECK([ws lineBreakBeforeIndex: 6 withinRange: NSMakeRange(0, [ws length])] == 5,
              "break inside 'bar' after double space returns 5");

        // Non-breaking spaces (NBSP 0x00A0 and NNBSP 0x202F) are not break opportunities
        NSAttributedString *nbsp = attrStr(@"foo\u00A0bar\u202Fbaz");
        CHECK([nbsp lineBreakBeforeIndex: 10 withinRange: NSMakeRange(0, [nbsp length])] == NSNotFound,
              "NBSP and NNBSP do not produce line breaks");

        // Newline, standalone CR, and CRLF handling (must not split \r\n even across subrange end)
        NSAttributedString *nl = attrStr(@"a\r\nb\nc\rd");
        NSRange nlFull = NSMakeRange(0, [nl length]);
        CHECK([nl lineBreakBeforeIndex: 2 withinRange: nlFull] == NSNotFound, "must not break inside CRLF");
        CHECK([nl lineBreakBeforeIndex: 2 withinRange: NSMakeRange(0, 2)] == NSNotFound,
              "must not break inside CRLF at subrange end");
        CHECK([nl lineBreakBeforeIndex: 3 withinRange: nlFull] == 3, "break after CRLF returns index of 'b'");
        CHECK([nl lineBreakBeforeIndex: 5 withinRange: nlFull] == 5, "break after LF returns index of 'c'");
        CHECK([nl lineBreakBeforeIndex: 7 withinRange: nlFull] == 7, "break after standalone CR returns index of 'd'");

        // Hyphen break
        NSAttributedString *hy = attrStr(@"long-word");
        NSRange hyFull = NSMakeRange(0, [hy length]);
        CHECK([hy lineBreakBeforeIndex: 7 withinRange: hyFull] == 5, "break after hyphen returns 5");
        CHECK([hy lineBreakBeforeIndex: 5 withinRange: hyFull] == 5, "break at char after hyphen returns 5");
        CHECK([hy lineBreakBeforeIndex: 4 withinRange: hyFull] == NSNotFound, "no break before hyphen");

        // Subrange limits break search strictly to > range.location and <= NSMaxRange(range)
        CHECK([s lineBreakBeforeIndex: 8 withinRange: NSMakeRange(6, 5)] == NSNotFound,
              "break at range.location itself is excluded");
        CHECK([s lineBreakBeforeIndex: 8 withinRange: NSMakeRange(5, 6)] == 6,
              "break char at range.location > 0 is found");
        CHECK([s lineBreakBeforeIndex: 14 withinRange: NSMakeRange(6, 10)] == 12,
              "break within subrange is found");
        CHECK([s lineBreakBeforeIndex: 14 withinRange: NSMakeRange(0, 10)] == 6,
              "index past NSMaxRange(range) clamps to rangeEnd");

        // Trailing whitespace at index == length
        NSAttributedString *trail = attrStr(@"foo ");
        CHECK([trail lineBreakBeforeIndex: 4 withinRange: NSMakeRange(0, 4)] == 4,
              "trailing whitespace at index == length returns length");

        // Boundary and empty cases
        NSAttributedString *empty = attrStr(@"");
        CHECK([empty lineBreakBeforeIndex: 0 withinRange: NSMakeRange(0, 0)] == NSNotFound, "empty string returns NSNotFound");
        CHECK([s lineBreakBeforeIndex: 8 withinRange: NSMakeRange(0, 0)] == NSNotFound, "empty range returns NSNotFound");
        CHECK([s lineBreakBeforeIndex: 0 withinRange: full] == NSNotFound, "index 0 returns NSNotFound");
        CHECK([s lineBreakBeforeIndex: 100 withinRange: NSMakeRange(50, 10)] == NSNotFound,
              "out-of-bounds range returns NSNotFound");
        CHECK([s lineBreakBeforeIndex: 100 withinRange: full] == 12,
              "index past length clamps to end of range");
        CHECK([s lineBreakBeforeIndex: 100 withinRange: NSMakeRange(0, NSUIntegerMax)] == 12,
              "huge range length does not overflow");
    }
    printf(failures ? "FAIL appkit-attributed-string-line-break\n" : "PASS appkit-attributed-string-line-break\n");
    return failures != 0;
}
