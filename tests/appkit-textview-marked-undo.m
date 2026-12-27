// CFLAGS: -framework AppKit
//
// Undo of text that an input method composes. As observed on macOS 26 (black-box), all of a composition is one step: undo takes back
// the marked and the committed text at once and restores what they replaced, and redo inserts the committed text without a mark.
// Text that is typed, inserted or deleted backwards joins the step before it, unless something else was recorded since.
// Letters that replace the one just typed, as an accent does, are one step with it too.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(const char *what, NSTextView *view, NSString *string, BOOL canUndo, BOOL marked) {
    if ([[view string] isEqualToString: string] && [[view undoManager] canUndo] == canUndo && [view hasMarkedText] == marked)
        return;
    failures++;
    printf("FAIL %s: \"%s\", can undo %d, marked %d; expected \"%s\", %d, %d\n", what, [[view string] UTF8String], [[view undoManager] canUndo],
           [view hasMarkedText], [string UTF8String], canUndo, marked);
}

// Turns the letter e into an accented one the second time a key is pressed.
@interface AccentView : NSTextView {
@public
    int keys;
    BOOL inserting;
}
@end
@implementation AccentView
- (void) insertText: (id) string replacementRange: (NSRange) range {
    if (inserting) {
        [super insertText: string replacementRange: range];
        return;
    }
    inserting = YES;
    keys++;
    if (keys == 2)
        [super insertText: @"\u00E9" replacementRange: NSMakeRange([self selectedRange].location - 1, 1)];
    else
        [super insertText: string replacementRange: range];
    inserting = NO;
}
// A key can arrive here too.
- (void) insertText: (id) string {
    if (inserting)
        [super insertText: string];
    else
        [self insertText: string replacementRange: NSMakeRange(NSNotFound, 0)];
}
@end

@interface Other : NSObject {
@public
    NSUndoManager *manager;
}
@end
@implementation Other
- (NSUndoManager *) undoManagerForTextView: (NSTextView *) view {
    return manager;
}
- (void) undoOther: (id) sender {
}
@end

static id createView(Class class, NSString *string, NSRange selection) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered defer: NO];
    NSTextView *view = [[[class alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [view setAllowsUndo: YES];
    [[window contentView] addSubview: view];
    [window makeFirstResponder: view];
    [view setString: string];
    [view setSelectedRange: selection];
    [[view undoManager] removeAllActions];
    return view;
}

// Ends the undo group of the event.
static void endEvent(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

static void mark(NSTextView *view, NSString *string, NSRange replacement) {
    [view setMarkedText: string selectedRange: NSMakeRange([string length], 0) replacementRange: replacement];
    endEvent();
}

static void commit(NSTextView *view, NSString *string) {
    [view insertText: string replacementRange: NSMakeRange(NSNotFound, 0)];
    endEvent();
}

static void undoAndRedo(const char *what, NSTextView *view, NSString *before, NSString *after) {
    expect(what, view, after, YES, NO);
    [[view undoManager] undo];
    endEvent();
    expect(what, view, before, NO, NO);
    [[view undoManager] redo];
    endEvent();
    expect(what, view, after, YES, NO);
    [[view undoManager] undo];
    endEvent();
    expect(what, view, before, NO, NO);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRange none = NSMakeRange(NSNotFound, 0);

        NSTextView *view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        mark(view, @"n", none);
        expect("marked", view, @"anb", YES, YES);
        mark(view, @"ni", none);
        expect("marked again", view, @"anib", YES, YES);
        commit(view, @"\u4F60");
        undoAndRedo("committed", view, @"ab", @"a\u4F60b");

        view = createView([NSTextView class], @"abcd", NSMakeRange(1, 2));
        mark(view, @"n", none);
        commit(view, @"X");
        undoAndRedo("over a selection", view, @"abcd", @"aXd");

        view = createView([NSTextView class], @"abcd", NSMakeRange(4, 0));
        mark(view, @"n", NSMakeRange(1, 1));
        commit(view, @"XYZ");
        undoAndRedo("over a range", view, @"abcd", @"aXYZcd");

        view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        mark(view, @"n", none);
        [view unmarkText];
        endEvent();
        undoAndRedo("unmarked", view, @"ab", @"anb");

        view = createView([NSTextView class], @"abcd", NSMakeRange(1, 2));
        mark(view, @"n", none);
        mark(view, @"", none);
        undoAndRedo("cancelled", view, @"abcd", @"ad");

        // The selection within marked text does not matter.
        view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        mark(view, @"nihao", none);
        [view setMarkedText: @"nihao" selectedRange: NSMakeRange(1, 2) replacementRange: none];
        endEvent();
        mark(view, @"ni", none);
        commit(view, @"X");
        undoAndRedo("selection in the marked text", view, @"ab", @"aXb");

        // Some input methods remove the marked text before they commit.
        view = createView([NSTextView class], @"abcd", NSMakeRange(1, 2));
        mark(view, @"n", none);
        [view setMarkedText: @"" selectedRange: NSMakeRange(0, 0) replacementRange: none];
        commit(view, @"X");
        commit(view, @"Y");
        [view deleteBackward: nil];
        endEvent();
        undoAndRedo("removed, then committed", view, @"abcd", @"aXd");

        // Text joins only the latest action.
        Other *other = [[Other new] autorelease];
        view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        commit(view, @"x");
        [[view undoManager] registerUndoWithTarget: other selector: @selector(undoOther:) object: nil];
        endEvent();
        commit(view, @"y");
        [[view undoManager] undo];
        endEvent();
        expect("after another action", view, @"axb", YES, NO);
        [[view undoManager] undo];
        endEvent();
        expect("the other action", view, @"axb", YES, NO);
        [[view undoManager] undo];
        endEvent();
        expect("before the other action", view, @"ab", NO, NO);

        view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        commit(view, @"x");
        [[view undoManager] removeAllActions];
        commit(view, @"y");
        undoAndRedo("after removeAllActions", view, @"axb", @"axyb");

        view = createView([NSTextView class], @"abcd", NSMakeRange(1, 0));
        commit(view, @"x");
        [view insertText: @"" replacementRange: NSMakeRange(4, 1)];
        endEvent();
        [[view undoManager] undo];
        endEvent();
        expect("deleted elsewhere", view, @"axbcd", YES, NO);

        view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        [view setDelegate: (id) other];
        other->manager = [[NSUndoManager new] autorelease];
        commit(view, @"x");
        other->manager = [[NSUndoManager new] autorelease];
        commit(view, @"y");
        undoAndRedo("another undo manager", view, @"axb", @"axyb");

        NSPasteboard *pasteboard = [NSPasteboard pasteboardWithName: @"appkit-textview-marked-undo"];
        [pasteboard clearContents];
        [pasteboard setString: @"p" forType: NSPasteboardTypeString];
        view = createView([NSTextView class], @"ab", NSMakeRange(1, 0));
        commit(view, @"x");
        [view readSelectionFromPasteboard: pasteboard type: NSPasteboardTypeString];
        endEvent();
        commit(view, @"y");
        expect("read from a pasteboard", view, @"axpyb", YES, NO);
        [[view undoManager] undo];
        endEvent();
        expect("typed after reading", view, @"axpb", YES, NO);
        [[view undoManager] undo];
        endEvent();
        expect("reading", view, @"axb", YES, NO);

        AccentView *accent = createView([AccentView class], @"abc", NSMakeRange(1, 0));
        for (int i = 0; i < 3; i++) {
            [accent keyDown: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [[accent window] windowNumber] context: nil characters: @"e"
                           charactersIgnoringModifiers: @"e" isARepeat: NO keyCode: 14]];
            endEvent();
        }
        if (accent->keys == 3)
            undoAndRedo("accent", accent, @"abc", @"a\u00E9ebc");
        else
            printf("%d keys inserted text; the accent is not checked\n", accent->keys);
    }
    printf(failures == 0 ? "PASS\n" : "%d failures\n", failures);
    return failures == 0 ? 0 : 1;
}
