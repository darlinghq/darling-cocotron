/*
Guest test: -[NSTextView changeFont:] with a selection that ends at the end of the text. The font change is made by the
shared font manager (as macOS does: it ignores the sender's own convertFont:), so this runs on macOS 26.7.3 and 10.14.4 too.
The loop asked the storage for the font at index == length, which raised between beginEditing and endEditing, so the storage
kept an open editing count and never processed another edit. A bold command on "select all" of a note hit it.
Deletion probe: restore `while (nextCharIndex <= maxCharIndex)` and the first check reports FAIL (the call raises).
Delete the _registerAttributesUndoForRange: call in changeFont: and the undo checks report FAIL.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass) failures++;
}

static BOOL isBold(NSFont *font) { return ([[NSFontManager sharedFontManager] traitsOfFont:font] & NSBoldFontMask) != 0; }

// Makes the font manager turn the selection bold (a font menu does so through its target).
static void makeBold(NSTextView *view) {
    NSFontManager *fm = [NSFontManager sharedFontManager];
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:@"Bold" action:NULL keyEquivalent:@""] autorelease];
    [item setTag:NSBoldFontMask];
    [fm setSelectedFont:[NSFont systemFontOfSize:12] isMultiple:NO];
    [fm setTarget:view];
    [fm addFontTrait:item];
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
        NSFont *small = [NSFont systemFontOfSize:12];
        NSFont *big = [NSFont systemFontOfSize:20];
        NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] initWithString:@"aaa bbb"
                                                                                  attributes:@{NSFontAttributeName : small}] autorelease];
        [text addAttribute:NSFontAttributeName value:big range:NSMakeRange(4, 3)];
        [[view textStorage] setAttributedString:text];
        UndoDelegate *delegate = [[[UndoDelegate alloc] init] autorelease];
        [view setDelegate:delegate];
        [view setAllowsUndo:YES];
        NSUndoManager *undoManager = [delegate undoManager];

        BOOL raised = NO;
        [view setSelectedRange:NSMakeRange(0, [text length])];
        [undoManager beginUndoGrouping];
        @try { makeBold(view); }
        @catch (NSException *e) { raised = YES; fprintf(stderr, "raised %s\n", [[e description] UTF8String]); }
        [undoManager endUndoGrouping];
        expect(!raised, "changeFont: over the whole text does not raise");

        NSFont *first = [[view textStorage] attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        NSFont *last = [[view textStorage] attribute:NSFontAttributeName atIndex:6 effectiveRange:NULL];
        expect(isBold(first) && [first pointSize] == [small pointSize], "the first run is bold and keeps its size");
        expect(isBold(last) && [last pointSize] == [big pointSize], "the last run is bold and keeps its size");

        // One undo restores every changed run.
        expect([undoManager canUndo], "the change is recorded for undo");
        if ([undoManager canUndo]) [undoManager undo];
        first = [[view textStorage] attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        last = [[view textStorage] attribute:NSFontAttributeName atIndex:6 effectiveRange:NULL];
        expect(!isBold(first) && !isBold(last) && [first pointSize] == [small pointSize] && [last pointSize] == [big pointSize],
               "one undo restores both runs");
        [undoManager removeAllActions];
        // The undo manager does not group by event: nothing below runs inside a group, so it must not register undo.
        [view setAllowsUndo:NO];

        // The storage is not left in an open editing session: an edit after the command is processed.
        [[view textStorage] replaceCharactersInRange:NSMakeRange(0, 0) withString:@"x"];
        expect([[[view textStorage] string] isEqualToString:@"xaaa bbb"], "a later edit is applied");
        expect([[view layoutManager] numberOfGlyphs] == 8, "and reaches the layout");

        // A caret at the end of the text changes only the typing attributes and leaves the text alone.
        [view setSelectedRange:NSMakeRange([[view textStorage] length], 0)];
        NSString *before = [[[[view textStorage] string] copy] autorelease];
        BOOL typingBoldBefore = isBold([[view typingAttributes] objectForKey:NSFontAttributeName]);
        raised = NO;
        @try { makeBold(view); }
        @catch (NSException *e) { raised = YES; fprintf(stderr, "raised %s\n", [[e description] UTF8String]); }
        expect(!raised, "changeFont: with the caret at the end of the text does not raise");
        expect(!typingBoldBefore && isBold([[view typingAttributes] objectForKey:NSFontAttributeName]),
               "the typing font changed");
        expect([[[view textStorage] string] isEqualToString:before], "and the text is unchanged");
        fprintf(stderr, "RESULT failures=%d\n", failures);
    }
    return failures ? 1 : 0;
}
