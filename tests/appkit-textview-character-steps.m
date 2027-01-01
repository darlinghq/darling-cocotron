// CFLAGS: -framework AppKit
//
// The arrow keys, Backspace and Forward Delete take an emoji, a flag or a letter with its accents as one character. In scripts where
// a character is typed in several parts, such as Hebrew, Arabic, Devanagari and Thai, Backspace takes back only the last part.
// deleteBackwardByDecomposingPreviousCharacter: removes one code point. The numbers were measured on macOS 26 (black-box).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, const char *step, NSUInteger got, NSUInteger expected) {
    if (got != expected) {
        failures++;
        printf("FAIL %s, %s: %lu, expected %lu\n", what, step, (unsigned long) got, (unsigned long) expected);
    }
}

// The text is one character between "a" and "b". back and part are what Backspace and the decomposing variant remove.
static void character(NSTextView *view, const char *what, NSString *character, NSUInteger back, NSUInteger part) {
    NSString *string = [NSString stringWithFormat: @"a%@b", character];
    NSUInteger length = [character length];
    NSRange before = NSMakeRange(1, 0), after = NSMakeRange(1 + length, 0);

    [view setString: string];
    [view setSelectedRange: before];
    [view moveForward: nil];
    expect(what, "moveForward:", [view selectedRange].location, 1 + length);
    [view moveBackward: nil];
    expect(what, "moveBackward:", [view selectedRange].location, 1);
    [view moveRight: nil];
    expect(what, "moveRight:", [view selectedRange].location, 1 + length);
    [view moveLeft: nil];
    expect(what, "moveLeft:", [view selectedRange].location, 1);

    [view moveForwardAndModifySelection: nil];
    expect(what, "extend forward", [view selectedRange].length, length);
    [view moveBackwardAndModifySelection: nil];
    expect(what, "shrink back", [view selectedRange].length, 0);
    [view setSelectedRange: after];
    [view moveBackwardAndModifySelection: nil];
    expect(what, "extend backward", [view selectedRange].length, length);
    [view moveForwardAndModifySelection: nil];
    expect(what, "shrink forward", [view selectedRange].length, 0);

    [view setSelectedRange: before];
    [view deleteForward: nil];
    expect(what, "deleteForward:", [string length] - [[view string] length], length);

    [view setString: string];
    [view setSelectedRange: after];
    [view deleteBackward: nil];
    expect(what, "deleteBackward:", [string length] - [[view string] length], back);
    expect(what, "caret after deleteBackward:", [view selectedRange].location, 1 + length - back);

    [view setString: string];
    [view setSelectedRange: after];
    [view deleteBackwardByDecomposingPreviousCharacter: nil];
    expect(what, "deleteBackwardByDecomposing...", [string length] - [[view string] length], part);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];

        character(view, "letter", @"x", 1, 1);
        character(view, "emoji", @"\U0001F600", 2, 2);
        character(view, "heart with selector", @"\u2764\uFE0F", 2, 1);
        character(view, "emoji with skin tone", @"\U0001F44D\U0001F3FD", 4, 2);
        character(view, "family", @"\U0001F468\u200D\U0001F469\u200D\U0001F467", 8, 2);
        character(view, "flag", @"\U0001F1E9\U0001F1EA", 4, 2);
        character(view, "keycap", @"1\uFE0F\u20E3", 3, 1);
        character(view, "e with two accents", @"e\u0301\u0323", 3, 1);
        character(view, "Hangul letters", @"\u1112\u1161\u11AB", 3, 1);
        character(view, "Han outside the BMP", @"\U00020000", 2, 2);
        character(view, "Hebrew letter with point", @"\u05D1\u05B8", 1, 1);
        character(view, "Hebrew letter with accent", @"\u05D1\u0301", 2, 1);
        character(view, "Arabic letter with two marks", @"\u0628\u0651\u064E", 1, 1);
        character(view, "Devanagari syllable", @"\u0915\u093F", 1, 1);
        character(view, "Thai letter with vowel and tone", @"\u0E01\u0E35\u0E48", 1, 1);

        // A line break of two characters is deleted at once.
        [view setString: @"a\r\nb"];
        [view setSelectedRange: NSMakeRange(3, 0)];
        [view deleteBackward: nil];
        expect("CR LF", "deleteBackward:", [[view string] length], 2);
        [view setString: @"a\r\nb"];
        [view setSelectedRange: NSMakeRange(1, 0)];
        [view deleteForward: nil];
        expect("CR LF", "deleteForward:", [[view string] length], 2);

        [view setString: @"a\r\nb"];
        [view setSelectedRange: NSMakeRange(1, 0)];
        [view moveForward: nil];
        expect("CR LF", "moveForward:", [view selectedRange].location, 3);
        [view moveBackward: nil];
        expect("CR LF", "moveBackward:", [view selectedRange].location, 2);

        // Forward Delete takes one consonant of a conjunct, with what joins it to the next one.
        NSString *conjuncts[] = {@"\u0915\u094D\u0937", @"\u0915\u093C\u094D\u0937", @"\u0915\u094D\u200D\u0937", @"\u1780\u17D2\u1781"};
        NSUInteger first[] = {2, 3, 3, 2};
        for (int i = 0; i < 4; i++) {
            [view setString: conjuncts[i]];
            [view setSelectedRange: NSMakeRange(0, 0)];
            [view deleteForward: nil];
            expect("conjunct", "deleteForward:", [conjuncts[i] length] - [[view string] length], first[i]);
        }

        // The ends of the text.
        [view setString: @"\U0001F600"];
        [view setSelectedRange: NSMakeRange(0, 0)];
        [view moveBackward: nil];
        [view deleteBackward: nil];
        [view deleteBackwardByDecomposingPreviousCharacter: nil];
        expect("start", "caret", [view selectedRange].location, 0);
        [view moveForward: nil];
        [view moveForward: nil];
        [view deleteForward: nil];
        expect("end", "caret", [view selectedRange].location, 2);
        expect("ends", "text", [[view string] length], 2);

        // Repeated Backspace is undone at once.
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered defer: NO];
        [[window contentView] addSubview: view];
        [view setAllowsUndo: YES];
        [view setString: @"a\U0001F600\U0001F1E9\U0001F1EA"];
        [view setSelectedRange: NSMakeRange(7, 0)];
        [[view undoManager] removeAllActions];
        [view deleteBackward: nil];
        [view deleteBackward: nil];
        expect("undo", "deleted", [[view string] length], 1);
        [[view undoManager] undo];
        expect("undo", "restored", [[view string] isEqualToString: @"a\U0001F600\U0001F1E9\U0001F1EA"], YES);
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
