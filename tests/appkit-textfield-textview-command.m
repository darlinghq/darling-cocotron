// Copyright (C) 2026 Lê Đình Quốc Hưng (@bobbyshop-vui)
//
// An NSTextField is its field editor's delegate: it answers textView:doCommandBySelector: by asking its own
// delegate through control:textView:doCommandBySelector:, and answers NO when there is none.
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

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    check([[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease]);
    check([[[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)] autorelease]);
    printf(failures ? "FAILED\n" : "PASS\n");
    [pool drain];
    return failures != 0;
}
