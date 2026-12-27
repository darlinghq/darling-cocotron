// Copyright (C) 2026 Lubos Dolezel
//
// The delegate protocols of text and controls declare the messages that Apple documents for them, and all are optional
// (https://developer.apple.com/documentation/appkit/nscontroltexteditingdelegate and /nstextfielddelegate, /nscomboboxdelegate,
// /nstextviewdelegate). This is a test of the headers: it does not compile if a message is missing or required, or if a
// protocol does not adopt the one it is documented to. It also checks that a text field sends the messages. Prints PASS.
// Build: clang -framework AppKit appkit-text-delegate-protocols.m (no ARC)
#pragma clang diagnostic error "-Wobjc-method-access"
#pragma clang diagnostic error "-Wprotocol"
#pragma clang diagnostic error "-Wincompatible-pointer-types"
#import <AppKit/AppKit.h>
#include <stdio.h>

void callControl(id<NSControlTextEditingDelegate> delegate, NSNotification *note) {
    [delegate controlTextDidBeginEditing: note];
    [delegate controlTextDidChange: note];
    [delegate controlTextDidEndEditing: note];
}

void callField(id<NSTextFieldDelegate> field, id<NSComboBoxDelegate> comboBox, id<NSSearchFieldDelegate> search, NSNotification *note) {
    id<NSTextFieldDelegate> also = comboBox;

    callControl(field, note);
    callControl(also, note);
    callControl(search, note);
    [comboBox comboBoxSelectionDidChange: note];
}

void callText(id<NSTextViewDelegate> delegate, NSTextView *view, NSNotification *note) {
    [delegate textDidChange: note];
    [delegate textViewDidChangeSelection: note];
    [delegate textView: view doCommandBySelector: @selector(insertNewline:)];
    [delegate textView: view shouldChangeTextInRange: NSMakeRange(0, 0) replacementString: @""];
    [delegate undoManagerForTextView: view];
}

// Implements nothing, which is allowed
@interface Empty : NSObject <NSTextFieldDelegate, NSComboBoxDelegate, NSTextViewDelegate>
@end
@implementation Empty
@end

@interface Recorder : NSObject <NSTextFieldDelegate> {
@public
    int began, changed, ended;
}
@end
@implementation Recorder
- (void) controlTextDidBeginEditing: (NSNotification *) note { began++; }
- (void) controlTextDidChange: (NSNotification *) note { changed++; }
- (void) controlTextDidEndEditing: (NSNotification *) note { ended++; }
@end

// The controls declare what the field editor sends them, so that a subclass can call super
@interface Field : NSTextField
@end
@implementation Field
- (BOOL) textShouldBeginEditing: (NSText *) text { return [super textShouldBeginEditing: text]; }
- (BOOL) textShouldEndEditing: (NSText *) text { return [super textShouldEndEditing: text]; }
- (void) textDidBeginEditing: (NSNotification *) note { [super textDidBeginEditing: note]; }
- (void) textDidChange: (NSNotification *) note { [super textDidChange: note]; }
- (void) textDidEndEditing: (NSNotification *) note { [super textDidEndEditing: note]; }
@end
@interface Matrix : NSMatrix
@end
@implementation Matrix
- (void) textDidBeginEditing: (NSNotification *) note { [super textDidBeginEditing: note]; }
- (void) textDidChange: (NSNotification *) note { [super textDidChange: note]; }
- (void) textDidEndEditing: (NSNotification *) note { [super textDidEndEditing: note]; }
@end
@interface Table : NSTableView
@end
@implementation Table
- (void) textDidBeginEditing: (NSNotification *) note { [super textDidBeginEditing: note]; }
- (void) textDidChange: (NSNotification *) note { [super textDidChange: note]; }
- (void) textDidEndEditing: (NSNotification *) note { [super textDidEndEditing: note]; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100) styleMask: NSTitledWindowMask
                                                         backing: NSBackingStoreBuffered defer: NO];
        NSTextField *field = [[[Field alloc] initWithFrame: NSMakeRect(10, 10, 150, 24)] autorelease];
        Recorder *recorder = [[Recorder alloc] init];

        [field setDelegate: recorder];
        [[window contentView] addSubview: field];
        [window makeFirstResponder: field];
        [(NSTextView *) [field currentEditor] insertText: @"a" replacementRange: NSMakeRange(NSNotFound, 0)];
        [window makeFirstResponder: nil];

        BOOL passed = recorder->began == 1 && recorder->changed == 1 && recorder->ended == 1;
        printf("%s %d %d %d\n", passed ? "PASS" : "FAIL", recorder->began, recorder->changed, recorder->ended);
        return passed ? 0 : 1;
    }
}
