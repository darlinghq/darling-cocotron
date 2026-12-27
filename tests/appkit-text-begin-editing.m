// Copyright (C) 2026 Lubos Dolezel
//
// Editing begins with the first change by the user. The delegate is asked before that, until it agrees, and it is asked before
// editing ends only if editing began (https://developer.apple.com/documentation/appkit/nstextdelegate and
// /nscontroltexteditingdelegate). Changes by the program do not begin editing. The order of the messages was observed on macOS
// 26.7.3. Prints PASS.
// Build: clang -framework AppKit appkit-text-begin-editing.m (no ARC; -DDARLING in Darling)
#import <AppKit/AppKit.h>
#include <stdio.h>

static NSMutableString *messages;
static int failures;
static NSWindow *window;

@interface Delegate : NSObject {
@public
    BOOL refusesBegin, refusesEnd;
}
@end

@implementation Delegate
- (BOOL) mayBegin { [messages appendString: @"begin? "]; return !refusesBegin; }
- (BOOL) mayEnd { [messages appendString: @"end? "]; return !refusesEnd; }
- (BOOL) control: (NSControl *) control textShouldBeginEditing: (NSText *) editor { return [self mayBegin]; }
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) editor { return [self mayEnd]; }
- (void) controlTextDidBeginEditing: (NSNotification *) note { [messages appendString: @"began "]; }
- (void) controlTextDidChange: (NSNotification *) note { [messages appendString: @"changed "]; }
- (void) controlTextDidEndEditing: (NSNotification *) note { [messages appendString: @"ended "]; }
- (BOOL) textShouldBeginEditing: (NSText *) text { return [self mayBegin]; }
- (BOOL) textShouldEndEditing: (NSText *) text { return [self mayEnd]; }
- (void) textDidBeginEditing: (NSNotification *) note { [messages appendString: @"began "]; }
- (void) textDidChange: (NSNotification *) note { [messages appendString: @"changed "]; }
- (void) textDidEndEditing: (NSNotification *) note { [messages appendString: @"ended "]; }
@end

// A text view that also tells when its text may change
@interface ChangeDelegate : Delegate
@end
@implementation ChangeDelegate
- (BOOL) textView: (NSTextView *) view shouldChangeTextInRange: (NSRange) range replacementString: (NSString *) string {
    [messages appendString: @"change? "];
    return YES;
}
@end

static NSTextView *editorOf(id view) {
    return [view isKindOfClass: [NSTextView class]] ? view : (NSTextView *) [view currentEditor];
}

static void type(id view, NSString *string) {
    [editorOf(view) insertText: string replacementRange: NSMakeRange(NSNotFound, 0)];
}

// The messages since the last call, and the text
static void expect(id view, const char *step, NSString *expected, NSString *text) {
    NSString *now = editorOf(view) != nil ? [editorOf(view) string] : [view stringValue];
    if (![messages isEqual: expected] || ![now isEqual: text]) {
        printf("FAIL %s, %s: \"%s\" \"%s\"\n", [NSStringFromClass([view class]) UTF8String], step, [messages UTF8String], [now UTF8String]);
        failures++;
    }
    [messages setString: @""];
}

static void test(id view, Delegate *delegate, NSString *change) {
    [view setDelegate: (id) delegate];
    [[window contentView] addSubview: view];

    [window makeFirstResponder: view];
    expect(view, "focus", @"", @"");
    delegate->refusesBegin = YES;
    type(view, @"a");
    expect(view, "type, refused", @"begin? ", @"");
    type(view, @"a");
    expect(view, "type again, refused", @"begin? ", @"");
    if ([editorOf(view) shouldChangeTextInRange: NSMakeRange(0, 0) replacementString: @"q"])
        [messages appendString: @"allowed "];
    expect(view, "shouldChangeTextInRange:, refused", @"begin? ", @"");
    [editorOf(view) setString: @"zz"];
    expect(view, "setString:", @"", @"zz");
    [editorOf(view) deleteBackward: nil];
    expect(view, "delete, refused", @"begin? ", @"zz");
    [window makeFirstResponder: nil];
    expect(view, "leave without editing", @"ended ", @"zz");

    delegate->refusesBegin = NO;
    [window makeFirstResponder: view];
    [editorOf(view) setSelectedRange: NSMakeRange(2, 0)];
    type(view, @"a");
    expect(view, "type", [NSString stringWithFormat: @"begin? began %@changed ", change], @"zza");
    type(view, @"b");
    expect(view, "type again", [NSString stringWithFormat: @"%@changed ", change], @"zzab");
    delegate->refusesEnd = YES;
    if ([window makeFirstResponder: nil])
        [messages appendString: @"left "];
    expect(view, "leave, refused", @"end? ", @"zzab");
    delegate->refusesEnd = NO;
    [window makeFirstResponder: nil];
    expect(view, "leave", @"end? ended ", @"zzab");
    [window makeFirstResponder: view];
    [window makeFirstResponder: nil];
    expect(view, "focus and leave", @"ended ", @"zzab");

    [view setDelegate: nil];
    [view removeFromSuperview];
}

@interface NSResponder (Commands)
- (void) underline: (id) sender;
@end

// The least a view needs to know about a drag of a string
@interface Drag : NSObject {
@public
    NSPasteboard *pasteboard;
    NSPoint location;
}
@end
@implementation Drag
- (NSWindow *) draggingDestinationWindow { return window; }
- (NSDragOperation) draggingSourceOperationMask { return NSDragOperationCopy; }
- (NSPoint) draggingLocation { return location; }
- (NSPoint) draggedImageLocation { return location; }
- (NSImage *) draggedImage { return nil; }
- (NSPasteboard *) draggingPasteboard { return pasteboard; }
- (id) draggingSource { return nil; }
- (NSInteger) draggingSequenceNumber { return 1; }
- (NSInteger) draggingFormation { return 0; }
- (void) setDraggingFormation: (NSInteger) formation {}
- (BOOL) animatesToDestination { return NO; }
- (void) setAnimatesToDestination: (BOOL) animates {}
- (NSInteger) numberOfValidItemsForDrop { return 1; }
- (void) setNumberOfValidItemsForDrop: (NSInteger) number {}
- (NSInteger) springLoadingHighlight { return 0; }
- (void) resetSpringLoading {}
- (void) slideDraggedImageTo: (NSPoint) point {}
- (void) enumerateDraggingItemsWithOptions: (NSUInteger) options forView: (NSView *) view classes: (NSArray *) classes
                             searchOptions: (NSDictionary *) search usingBlock: (id) block {}
@end

typedef void (^Change)(NSTextView *view);

static NSTextView *makeView(NSString *text, BOOL rich, NSRange selection, Delegate *delegate) {
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(10, 10, 200, 80)] autorelease];
    [view setRichText: rich];
    [view setString: text];
    [view setDelegate: (id) delegate];
    [[window contentView] addSubview: view];
    [window makeFirstResponder: view];
    [view setSelectedRange: selection];
    return view;
}

// A change by the user, by way of a command: refused it asks once and changes neither the text nor its attributes; allowed it
// sends all messages.
static void testUser(const char *name, NSString *text, BOOL rich, NSRange selection, Change change) {
    ChangeDelegate *delegate = [[[ChangeDelegate alloc] init] autorelease];
    for (int refused = 1; refused >= 0; refused--) {
        NSTextView *view = makeView(text, rich, selection, delegate);
        NSAttributedString *before = [[[view textStorage] copy] autorelease];
        delegate->refusesBegin = refused;
        [messages setString: @""];
        change(view);
        BOOL same = [before isEqualToAttributedString: [view textStorage]];
        if (same != refused || ![messages isEqual: refused ? @"begin? " : @"begin? began change? changed "]) {
            printf("FAIL %s, %s: \"%s\", %s\n", name, refused ? "refused" : "allowed", [messages UTF8String], same ? "unchanged" : "changed");
            failures++;
        }
        [view setDelegate: nil];
        [view removeFromSuperview];
    }
}

// What sends no messages: a change by the program, or a command that has nothing to change
static void testSilent(const char *name, NSRange selection, BOOL changes, Change change) {
    ChangeDelegate *delegate = [[[ChangeDelegate alloc] init] autorelease];
    delegate->refusesBegin = YES;
    NSTextView *view = makeView(@"one two", YES, selection, delegate);
    NSAttributedString *before = [[[view textStorage] copy] autorelease];
    [messages setString: @""];
    change(view);
    if ([messages length] != 0 || [before isEqualToAttributedString: [view textStorage]] == changes) {
        printf("FAIL %s: \"%s\"\n", name, [messages UTF8String]);
        failures++;
    }
    [view setDelegate: nil];
    [view removeFromSuperview];
}

static void testCommands(void) {
    NSRange word = NSMakeRange(0, 3), end = NSMakeRange(7, 0);
    NSPasteboard *general = [NSPasteboard generalPasteboard], *dragged = [NSPasteboard pasteboardWithUniqueName];
    NSColorPanel *panel = [NSColorPanel sharedColorPanel];
    [panel setColor: [NSColor redColor]];

    testUser("cut:", @"one two", YES, word, ^(NSTextView *v) { [v cut: nil]; });
    [general clearContents];
    [general setString: @"P" forType: NSPasteboardTypeString];
    testUser("paste:", @"one two", YES, end, ^(NSTextView *v) { [v paste: nil]; });
    testUser("insertNewline:", @"one two", YES, end, ^(NSTextView *v) { [v insertNewline: nil]; });
    testUser("transpose:", @"one two", YES, NSMakeRange(2, 0), ^(NSTextView *v) { [v transpose: nil]; });
    testUser("insertCompletion:", @"alp", YES, NSMakeRange(3, 0), ^(NSTextView *v) {
        [v insertCompletion: @"alphabet" forPartialWordRange: NSMakeRange(0, 3) movement: NSRightTextMovement isFinal: YES];
    });
    testUser("alignRight:", @"one two", YES, end, ^(NSTextView *v) { [v alignRight: nil]; });
    testUser("underline:", @"one two", YES, word, ^(NSTextView *v) { [v underline: nil]; });
    testUser("changeColor:", @"one two", YES, word, ^(NSTextView *v) { [v changeColor: panel]; });
    testUser("changeColor:, plain text", @"one two", NO, word, ^(NSTextView *v) { [v changeColor: panel]; });
    [dragged clearContents];
    [dragged setString: @"D" forType: NSPasteboardTypeString];
    testUser("drop", @"one two", YES, end, ^(NSTextView *v) {
        Drag *drag = [[[Drag alloc] init] autorelease];
        drag->pasteboard = dragged;
        drag->location = [v convertPoint: NSMakePoint(10, 8) toView: nil];
        [v draggingEntered: (id) drag];
        if ([v prepareForDragOperation: (id) drag])
            [v performDragOperation: (id) drag];
    });

    testSilent("deleteForward: at the end", end, NO, ^(NSTextView *v) { [v deleteForward: nil]; });
    testSilent("deleteBackward: at the start", NSMakeRange(0, 0), NO, ^(NSTextView *v) { [v deleteBackward: nil]; });
    testSilent("deleteToEndOfLine: at the end", end, NO, ^(NSTextView *v) { [v deleteToEndOfLine: nil]; });
    testSilent("setAlignment:range:", end, YES, ^(NSTextView *v) { [v setAlignment: NSTextAlignmentRight range: NSMakeRange(0, 7)]; });
    testSilent("setBaseWritingDirection:range:", end, YES, ^(NSTextView *v) {
        [v setBaseWritingDirection: NSWritingDirectionRightToLeft range: NSMakeRange(0, 7)];
    });
    testSilent("replaceCharactersInRange:withString:", end, YES, ^(NSTextView *v) { [v replaceCharactersInRange: word withString: @"x"]; });
    testSilent("setTextColor:", end, YES, ^(NSTextView *v) { [v setTextColor: [NSColor redColor]]; });
}

// Without the keyboard focus, editing begins and ends with each change.
static void testUnfocused(void) {
    ChangeDelegate *delegate = [[[ChangeDelegate alloc] init] autorelease];
    NSTextView *view = makeView(@"", YES, NSMakeRange(0, 0), delegate);
    [window makeFirstResponder: nil];
    [messages setString: @""];
    delegate->refusesBegin = YES;
    type(view, @"a");
    expect(view, "without the focus, refused", @"begin? ", @"");
    delegate->refusesBegin = NO;
    type(view, @"a");
    expect(view, "without the focus", @"begin? began change? changed end? ended ", @"a");
    delegate->refusesEnd = YES;
    type(view, @"b");
    expect(view, "without the focus, end refused", @"begin? began change? changed end? ended ", @"ab");
    [view setDelegate: nil];
    [view removeFromSuperview];
}

@interface ClearingDelegate : Delegate
@end
@implementation ClearingDelegate
- (void) textDidBeginEditing: (NSNotification *) note { [[note object] setString: @""]; }
@end

static void testChangesOnTheWay(void) {
    // Cutting in a view that cannot be edited copies, and asks nothing.
    NSPasteboard *general = [NSPasteboard generalPasteboard];
    [general declareTypes: [NSArray arrayWithObject: NSPasteboardTypeString] owner: nil];
    [general setString: @"P" forType: NSPasteboardTypeString];
    Delegate *delegate = [[[Delegate alloc] init] autorelease];
    NSTextView *view = makeView(@"one two", YES, NSMakeRange(0, 3), delegate);
    [view setEditable: NO];
    [messages setString: @""];
    [view cut: nil];
    expect(view, "cut in a view that cannot be edited", @"", @"one two");
    if (![[general stringForType: NSPasteboardTypeString] isEqual: @"one"]) {
        printf("FAIL cut in a view that cannot be edited: not copied\n");
        failures++;
    }
    [view setDelegate: nil];
    [view removeFromSuperview];

#ifdef DARLING
    // The text can get shorter when editing begins. The same calls abort the program on macOS 26.7.3.
    delegate = [[[ClearingDelegate alloc] init] autorelease];
    view = makeView(@"one two", YES, NSMakeRange(7, 0), delegate);
    [view setMarkedText: @"x" selectedRange: NSMakeRange(1, 0) replacementRange: NSMakeRange(NSNotFound, 0)];
    if (![[view string] isEqual: @"x"]) {
        printf("FAIL composition after the text was removed: length %d\n", (int) [[view string] length]);
        failures++;
    }
    [view unmarkText];
    [view setDelegate: nil];
    [view removeFromSuperview];
#endif
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        messages = [[NSMutableString alloc] init];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSTitledWindowMask
                                               backing: NSBackingStoreBuffered defer: NO];
        test([[[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 150, 24)] autorelease], [[[Delegate alloc] init] autorelease], @"");
        test([[[NSTextView alloc] initWithFrame: NSMakeRect(10, 10, 150, 80)] autorelease], [[[ChangeDelegate alloc] init] autorelease], @"change? ");
        testCommands();
        testUnfocused();
        testChangesOnTheWay();
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
