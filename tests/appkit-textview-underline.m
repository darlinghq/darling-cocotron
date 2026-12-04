/*
Guest test: -[NSTextView underline:] toggles as macOS 26.7.3 and 10.14.4 do (the test runs there too): the first character
of a selection decides, so one that starts underlined loses the underline as a whole and one that starts plain is
underlined as a whole; a caret toggles the typing attributes from their current underline.
It read the underline at selection.location for a caret at the end of the text, which raised, and it set the typing
underline even after removing it.
Deletion probe: read the attribute at range.location for a caret again and the caret checks report FAIL.
Delete the undo registration (_addAttribute:/_removeAttribute:) and the undo checks report FAIL.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass) failures++;
}

static NSInteger underlineAt(NSTextView *view, NSUInteger index) {
    return [[[view textStorage] attribute:NSUnderlineStyleAttributeName atIndex:index effectiveRange:NULL] integerValue];
}

// A view without a window has no undo manager of its own: the delegate supplies one.
@interface UndoDelegate : NSObject {
    NSUndoManager *undoManager;
}
- (NSUndoManager *)undoManager;
@end
@implementation UndoDelegate
- (id)init {
    if ((self = [super init])) {
        undoManager = [[NSUndoManager alloc] init];
        [undoManager setGroupsByEvent:NO];
    }
    return self;
}
- (NSUndoManager *)undoManager { return undoManager; }
- (NSUndoManager *)undoManagerForTextView:(NSTextView *)textView { return undoManager; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSTextView *view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 400, 200)];
        [view setRichText:YES];
        [view setEditable:YES];
        [view setString:@"abcd"];
        UndoDelegate *delegate = [[[UndoDelegate alloc] init] autorelease];
        [view setDelegate:delegate];
        [view setAllowsUndo:YES];
        NSUndoManager *undoManager = [delegate undoManager];

        // A caret at the end of the text (index == length) toggles the typing attributes.
        BOOL raised = NO;
        [view setSelectedRange:NSMakeRange(4, 0)];
        @try { [view underline:nil]; } @catch (NSException *e) { raised = YES; fprintf(stderr, "raised %s\n", [[e description] UTF8String]); }
        expect(!raised, "underline: with the caret at the end of the text does not raise");
        expect([[[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] integerValue] == NSUnderlineStyleSingle,
               "a caret turns the typing underline on");
        expect(underlineAt(view, 3) == 0, "and leaves the text alone");
        [view underline:nil];
        expect([[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] == nil, "a second command turns the typing underline off");

        // A mixed selection whose first character is not underlined is underlined as a whole.
        [[view textStorage] addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(2, 2)];
        [view setSelectedRange:NSMakeRange(0, 4)];
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(underlineAt(view, 0) != 0 && underlineAt(view, 3) != 0, "a mixed selection that starts plain becomes underlined");
        expect([undoManager canUndo], "the change is recorded for undo");
        if ([undoManager canUndo]) [undoManager undo];
        expect(underlineAt(view, 0) == 0 && underlineAt(view, 1) == 0 && underlineAt(view, 2) != 0 && underlineAt(view, 3) != 0,
               "one undo restores the original mixed underline");
        [undoManager removeAllActions];
        [view setSelectedRange:NSMakeRange(0, 4)];
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(NSEqualRanges([view selectedRange], NSMakeRange(0, 4)), "and stays selected");
        expect([[[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] integerValue] != 0, "the typing underline is on");

        // A selection that starts underlined loses the underline as a whole, and the typing attributes lose it too.
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(underlineAt(view, 0) == 0 && underlineAt(view, 3) == 0, "a fully underlined selection is not underlined any more");
        expect([[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] == nil, "and the typing underline is off");
        if ([undoManager canUndo]) [undoManager undo];
        expect(underlineAt(view, 0) != 0 && underlineAt(view, 3) != 0, "one undo restores the underline");

        // A mixed selection that starts underlined also loses it (the first character decides).
        [undoManager removeAllActions];
        [[view textStorage] removeAttribute:NSUnderlineStyleAttributeName range:NSMakeRange(0, 4)];
        [[view textStorage] addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(0, 2)];
        [view setSelectedRange:NSMakeRange(0, 4)];
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(underlineAt(view, 0) == 0 && underlineAt(view, 1) == 0 && underlineAt(view, 3) == 0,
               "a mixed selection that starts underlined loses the underline");

        // A caret inside an underlined run turns the typing underline off, in a plain run on.
        [undoManager removeAllActions];
        [[view textStorage] removeAttribute:NSUnderlineStyleAttributeName range:NSMakeRange(0, 4)];
        [[view textStorage] addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(0, 2)];
        [view setSelectedRange:NSMakeRange(1, 0)];
        expect([[[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] integerValue] != 0, "the typing underline follows the run");
        [view underline:nil];
        expect([[[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] integerValue] == 0, "a caret in an underlined run turns it off");
        [view setSelectedRange:NSMakeRange(3, 0)];
        [view underline:nil];
        expect([[[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] integerValue] != 0, "a caret in a plain run turns it on");
        fprintf(stderr, "RESULT failures=%d\n", failures);
    }
    return failures ? 1 : 0;
}
