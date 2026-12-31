// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)
//
// An NSTextField is its field editor's delegate: it answers textView:doCommandBySelector: by asking its own
// delegate through control:textView:doCommandBySelector:, and answers NO when there is none.
// Through the field editor the delegate is asked once per command, and not at all for a command sent to the field
// itself (observed on macOS 26.7.3).
// Documented: NSControlTextEditingDelegate, NSTextViewDelegate. Needs a window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c, what) do { if (!(c)) { failures++; printf("FAIL %s\n", what); } } while (0)

@interface Delegate : NSObject <NSTextFieldDelegate> {
  @public
    int asked;
    BOOL answer;
}
@end
@implementation Delegate
- (BOOL) control: (NSControl *) control textView: (NSTextView *) textView doCommandBySelector: (SEL) selector {
    asked++;
    return answer;
}
@end

static void check(NSTextField *field) {
    NSTextView *editor = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease];
    CHECK([field respondsToSelector: @selector(textView:doCommandBySelector:)], "responds");
    if (![field respondsToSelector: @selector(textView:doCommandBySelector:)])
        return;
    id<NSTextViewDelegate> target = (id<NSTextViewDelegate>) field;
    CHECK(![target textView: editor doCommandBySelector: @selector(insertNewline:)], "no delegate gives NO");
    Delegate *delegate = [[[Delegate alloc] init] autorelease];
    [field setDelegate: delegate];
    delegate->answer = YES;
    CHECK([target textView: editor doCommandBySelector: @selector(insertNewline:)], "delegate YES is returned");
    delegate->answer = NO;
    CHECK(![target textView: editor doCommandBySelector: @selector(insertNewline:)], "delegate NO is returned");
    CHECK(delegate->asked == 2, "delegate asked once per command");
    [field setDelegate: nil];
}

static void checkEditing(NSTextField *field) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    Delegate *delegate = [[[Delegate alloc] init] autorelease];
    [[window contentView] addSubview: field];
    [field setDelegate: delegate];
    [window orderFront: nil];
    NSString *commands[] = {@"insertNewline:", @"unknownCommand:"};
    for (int i = 0; i < 2; i++) {
        [window makeFirstResponder: nil]; // Return ends the editing of the command before
        [window makeFirstResponder: field];
        NSTextView *editor = (NSTextView *) [field currentEditor];
        CHECK(editor != nil, "the field has an editor");
        delegate->asked = 0;
        [editor doCommandBySelector: NSSelectorFromString(commands[i])];
        CHECK(delegate->asked == 1, "a command of the field editor asks the delegate once");
        if (delegate->asked != 1)
            printf("  %s asked %d times\n", [commands[i] UTF8String], delegate->asked);
    }
    delegate->asked = 0;
    [field doCommandBySelector: NSSelectorFromString(@"unknownCommand:")];
    CHECK(delegate->asked == 0, "a command sent to the field itself does not ask the delegate");
    [field setDelegate: nil];
    [window orderOut: nil];
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    check([[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease]);
    check([[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease]);
    checkEditing([[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease]);
    checkEditing([[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease]);
    checkEditing([[[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 100, 26)] autorelease]);
    printf(failures ? "FAILED\n" : "PASS\n");
    [pool drain];
    return failures != 0;
}
