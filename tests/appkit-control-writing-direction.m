// The base writing direction of controls and cells: natural until set, and carried into the
// paragraph style of the text a control builds from a plain string.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(int ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    failures += !ok;
}

static NSWritingDirection styleDirection(NSAttributedString *string) {
    NSParagraphStyle *style = [string attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
    return [style baseWritingDirection];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
        NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
        NSCell *cell = [[[NSCell alloc] initTextCell: @"abc"] autorelease];

        expect([field baseWritingDirection] == NSWritingDirectionNatural, "a new text field is natural");
        expect([button baseWritingDirection] == NSWritingDirectionNatural, "a new button is natural");
        expect([cell baseWritingDirection] == NSWritingDirectionNatural, "a new text cell is natural");
        expect([[[[NSCell alloc] init] autorelease] baseWritingDirection] == NSWritingDirectionNatural, "a plain cell is natural");

        [field setStringValue: @"abc"];
        expect(styleDirection([field attributedStringValue]) == NSWritingDirectionNatural, "the field's string is natural");

        [field setBaseWritingDirection: NSWritingDirectionRightToLeft];
        expect([field baseWritingDirection] == NSWritingDirectionRightToLeft &&
                      [[field cell] baseWritingDirection] == NSWritingDirectionRightToLeft,
              "setting the control sets the cell");
        expect(styleDirection([field attributedStringValue]) == NSWritingDirectionRightToLeft, "the field's string follows");

        [button setTitle: @"abc"];
        [button setBaseWritingDirection: NSWritingDirectionLeftToRight];
        expect([button baseWritingDirection] == NSWritingDirectionLeftToRight, "a button keeps its direction");

        [cell setBaseWritingDirection: NSWritingDirectionRightToLeft];
        expect(styleDirection([cell attributedStringValue]) == NSWritingDirectionRightToLeft, "a cell's string follows");
    }
    printf(failures ? "FAILED\n" : "ALL PASSED\n");
    return failures != 0;
}
