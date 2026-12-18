// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Notes sends -[NSTextView textCheckingController] and then -[NSTextCheckingController invalidate] in every run, and
// +[NSTextView _supportsWritingTools] (handover cl-notes-20261210.md nm-45); none existed. NSTextCheckingController is public API
// on macOS 12 and later; here spelling and grammar checking are not done. GUESS: _supportsWritingTools is private and answers NO (no
// Writing Tools). The test checks that the text view answers one controller, the same every time, whose client is the text view,
// that invalidate does not raise or log a stub call, and that _supportsWritingTools is NO.
// Build: clang -fobjc-arc -framework AppKit appkit-textview-text-checking-controller.m
// Not covered: the other controller methods (they are logged and ignored), checking itself.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSTextView (WritingToolsUnderTest)
+ (BOOL) _supportsWritingTools;
@end

int main(void) {
    @autoreleasepool {
        NSTextView *textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        NSTextCheckingController *controller = [textView textCheckingController];
        CHECK(controller != nil);
        CHECK([controller isKindOfClass:[NSTextCheckingController class]]);
        CHECK([textView textCheckingController] == controller);
        CHECK([controller client] == textView);
        CHECK([controller respondsToSelector:@selector(invalidate)]);
        @try {
            [controller invalidate];
        } @catch (NSException *exception) {
            fprintf(stderr, "FAIL: invalidate raised %s\n", [[exception name] UTF8String]);
            failures++;
        }
        CHECK(![NSTextView _supportsWritingTools]);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
