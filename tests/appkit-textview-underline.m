/*
Guest test: -[NSTextView underline:] toggles like TextEdit.
It read the underline at selection.location only, which raised for a caret at the end of the text and let the first character
decide a mixed selection, and it set the typing underline even after removing it.
Deletion probe: read the attribute at range.location again and the mixed-selection and caret checks report FAIL.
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

        // A mixed selection (the first character underlined, the rest not) is underlined as a whole.
        [[view textStorage] addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(0, 2)];
        [view setSelectedRange:NSMakeRange(0, 4)];
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(underlineAt(view, 0) != 0 && underlineAt(view, 3) != 0, "a mixed selection becomes underlined");
        expect([undoManager canUndo], "the change is recorded for undo");
        if ([undoManager canUndo]) [undoManager undo];
        expect(underlineAt(view, 0) != 0 && underlineAt(view, 1) != 0 && underlineAt(view, 2) == 0 && underlineAt(view, 3) == 0,
               "one undo restores the original mixed underline");
        [undoManager removeAllActions];
        [view setSelectedRange:NSMakeRange(0, 4)];
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(NSEqualRanges([view selectedRange], NSMakeRange(0, 4)), "and stays selected");
        expect([[[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] integerValue] != 0, "the typing underline is on");

        // A fully underlined selection loses the underline, and the typing attributes lose it too.
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect(underlineAt(view, 0) == 0 && underlineAt(view, 3) == 0, "a fully underlined selection is not underlined any more");
        if ([undoManager canUndo]) [undoManager undo];
        expect(underlineAt(view, 0) != 0 && underlineAt(view, 3) != 0, "one undo restores the underline");
        [undoManager beginUndoGrouping];
        [view underline:nil];
        [undoManager endUndoGrouping];
        expect([[view typingAttributes] objectForKey:NSUnderlineStyleAttributeName] == nil, "and the typing underline is off");
        fprintf(stderr, "RESULT failures=%d\n", failures);
    }
    return failures ? 1 : 0;
}
