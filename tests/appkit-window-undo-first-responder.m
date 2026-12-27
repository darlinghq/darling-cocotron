// Copyright (C) 2026 Darling contributors
//
// "Undo and the Responder Chain" in Apple's Undo Architecture: undo and redo use the undo manager that the first
// responder, or a responder after it, returns. Not run on macOS.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface OwnUndoView : NSView {
@public
    NSUndoManager *own;
    int value;
}
- (void) setNumber: (NSNumber *) number;
@end
@implementation OwnUndoView
- (BOOL) acceptsFirstResponder { return YES; }
- (NSUndoManager *) undoManager { return own != nil ? own : [super undoManager]; }
- (void) setNumber: (NSNumber *) number {
    [[self undoManager] registerUndoWithTarget: self selector: @selector(setNumber:)
                                        object: [NSNumber numberWithInt: value]];
    value = [number intValue];
}
@end

static int failures;
static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "ok" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSWindow *window;
static BOOL can(SEL action) {
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle: @"" action: action keyEquivalent: @""] autorelease];
    return [(id<NSMenuItemValidation>) window validateMenuItem: item];
}
static void perform(SEL action) {
    expect([window tryToPerform: action with: nil], "the window has the action");
}
// An undo group of an undo manager ends with the turn of the run loop.
static void turn(void) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100) styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered defer: NO];
        NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 60, 150, 22)];
        OwnUndoView *shared = [[OwnUndoView alloc] initWithFrame: NSMakeRect(10, 30, 50, 20)];
        OwnUndoView *separate = [[OwnUndoView alloc] initWithFrame: NSMakeRect(70, 30, 50, 20)];
        separate->own = [[NSUndoManager alloc] init];
        [[window contentView] addSubview: field];
        [[window contentView] addSubview: shared];
        [[window contentView] addSubview: separate];

        [window makeFirstResponder: nil];
        expect(!can(@selector(undo:)) && !can(@selector(redo:)), "nothing to undo at first");

        [window makeFirstResponder: shared];
        [shared setNumber: [NSNumber numberWithInt: 1]];
        turn();
        expect(can(@selector(undo:)), "a view without an undo manager of its own uses that of the window");
        [window makeFirstResponder: nil];
        expect(can(@selector(undo:)), "the window as first responder uses its own");

        [window makeFirstResponder: separate];
        expect(!can(@selector(undo:)), "a view with an undo manager of its own has nothing to undo");
        [separate setNumber: [NSNumber numberWithInt: 5]];
        turn();
        expect(can(@selector(undo:)), "the change in that view can be undone");
        perform(@selector(undo:));
        expect(separate->value == 0 && shared->value == 1, "undo changes that view and not the other one");
        expect(!can(@selector(undo:)) && can(@selector(redo:)), "then redo is possible");
        perform(@selector(redo:));
        expect(separate->value == 5 && shared->value == 1, "redo does it again");

        [window makeFirstResponder: field];
        NSText *editor = [field currentEditor];
        [(NSTextView *) editor insertText: @"abc" replacementRange: NSMakeRange(NSNotFound, 0)];
        turn();
        expect([[editor string] isEqualToString: @"abc"] && can(@selector(undo:)), "typing in a text field can be undone");
        perform(@selector(undo:));
        expect([[editor string] isEqualToString: @""] && shared->value == 1, "undo takes the text back");
        expect(can(@selector(redo:)), "then redo is possible in the text field");
        perform(@selector(redo:));
        expect([[editor string] isEqualToString: @"abc"], "redo puts the text back");

        [window makeFirstResponder: nil];
        expect(can(@selector(undo:)), "after editing, undo is for the window again");
        perform(@selector(undo:));
        expect(shared->value == 0, "and changes the view that uses its undo manager");
    }
    printf("%s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
