// CFLAGS: -framework AppKit
// An emoji sequence or a letter with its marks is one unit to a text view: arrow keys and Delete pass it whole, a click
// lands before or after it, and a selection that would begin inside it is widened. Passes on macOS 26 too.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, const char *which, NSRange got, NSRange wanted) {
    if (!NSEqualRanges(got, wanted)) {
        failures++;
        printf("FAIL %s, %s: {%lu, %lu} instead of {%lu, %lu}\n", which, what, (unsigned long) got.location,
               (unsigned long) got.length, (unsigned long) wanted.location, (unsigned long) wanted.length);
    }
}

@interface Watcher : NSObject <NSTextViewDelegate>
{
@public
    NSRange proposed, answer;
}
@end

@implementation Watcher
- (NSRange) textView: (NSTextView *) view willChangeSelectionFromCharacterRange: (NSRange) from
        toCharacterRange: (NSRange) to {
    proposed = to;
    return answer.location == NSNotFound ? to : answer;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextView *view = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)];
        [view setFont: [NSFont systemFontOfSize: 18]];

        // Family, flag, skin tone, keycap, variation selector, accented letter; each between two letters.
        NSString *sequences[] = {@"\U0001F468\u200D\U0001F469\u200D\U0001F467", @"\U0001F1E8\U0001F1FF",
                                 @"\U0001F44D\U0001F3FD", @"1\uFE0F\u20E3", @"\u2764\uFE0F", @"e\u0301"};
        const char *names[] = {"family", "flag", "skin tone", "keycap", "variation selector", "accent"};
        for (int i = 0; i < 6; i++) {
            NSString *text = [NSString stringWithFormat: @"a%@b", sequences[i]];
            NSUInteger n = [sequences[i] length];
            NSRange whole = NSMakeRange(1, n);
            [view setString: text];

            [view setSelectedRange: NSMakeRange(1, 0)];
            [view moveRight: nil];
            expect("right arrow", names[i], [view selectedRange], NSMakeRange(1 + n, 0));
            [view moveLeft: nil];
            expect("left arrow", names[i], [view selectedRange], NSMakeRange(1, 0));
            [view moveRightAndModifySelection: nil];
            expect("shift right", names[i], [view selectedRange], whole);

            [view setSelectedRange: NSMakeRange(1 + n, 0)];
            [view deleteBackward: nil];
            expect("Backspace", names[i], NSMakeRange([view selectedRange].location, [[view string] length]),
                   NSMakeRange(1, 2));
            [view setString: text];
            [view setSelectedRange: NSMakeRange(1, 0)];
            [view deleteForward: nil];
            expect("Delete", names[i], NSMakeRange([view selectedRange].location, [[view string] length]),
                   NSMakeRange(1, 2));

            [view setString: text];
            [view setSelectedRange: NSMakeRange(2, 0)];
            expect("caret set inside", names[i], [view selectedRange], NSMakeRange(1, 0));
            expect("caret proposed inside", names[i],
                   [view selectionRangeForProposedRange: NSMakeRange(2, 0) granularity: NSSelectByCharacter],
                   NSMakeRange(1, 0));
            // A start inside widens the selection to the whole.
            [view setSelectedRange: NSMakeRange(2, n)];
            expect("selection from inside", names[i], [view selectedRange], NSMakeRange(1, n + 1));
            [view setSelectedRange: NSMakeRange(0, 2)];
            expect("selection ending inside", names[i], [view selectedRange], NSMakeRange(0, 2));

            [[view layoutManager] ensureLayoutForTextContainer: [view textContainer]];
            NSRect line = [[view layoutManager] lineFragmentUsedRectForGlyphAtIndex: 0 effectiveRange: NULL];
            BOOL before = NO, after = NO, inside = NO;
            for (CGFloat x = 0; x <= 90; x += 1) {
                NSUInteger at = [view characterIndexForInsertionAtPoint: NSMakePoint(x, NSMidY(line))];
                before |= at == 1;
                after |= at == 1 + n;
                inside |= at > 1 && at < 1 + n;
            }
            expect("clicks before, after, inside", names[i], NSMakeRange(before * 2 + after, inside), NSMakeRange(3, 0));
        }

        // The delegate is asked about the widened selection, and its answer is widened too.
        Watcher *watcher = [[Watcher alloc] init];
        watcher->answer = NSMakeRange(NSNotFound, 0);
        [view setString: @"a\U0001F1E8\U0001F1FFb"];
        [view setSelectedRange: NSMakeRange(0, 0)];
        [view setDelegate: watcher];
        [view setSelectedRange: NSMakeRange(2, 1)];
        expect("delegate is asked", "flag", watcher->proposed, NSMakeRange(1, 4));
        watcher->answer = NSMakeRange(3, 0);
        [view setSelectedRange: NSMakeRange(0, 0)];
        expect("delegate answers inside", "flag", [view selectedRange], NSMakeRange(1, 0));
        [view setDelegate: nil];
        [watcher release];

        printf("%s\n", failures ? "FAIL" : "PASS");
        return failures != 0;
    }
}
