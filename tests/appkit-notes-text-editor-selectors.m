// Copyright (C) 2026 Cristian Magherusan-Stanciu
//
// Per the nm-44 batch (handover cl-notes-20261210.md) only -[NSImageView setSymbolScale:] was a run failure; the selectors here came from the
// Notes selector survey of the same batch. Selectors AppKit did not answer: NSClickGestureRecognizer numberOfClicksRequired, NSPressGestureRecognizer
// minimumPressDuration, +[NSTextInputContext localeForInputSource:] (private, GUESS from one application's use: the result gets
// hasPrefix:, so it is a string) and NSTextView writingToolsAllowedInputOptions / mathExpressionCompletionType (macOS 15 properties;
// their integer types are GUESS). All are stored or answered only. GUESS: the default press duration is 0.5 s (not documented here),
// the default click count is 1. The test checks the defaults, that each value round-trips (the click count and duration on separate
// recognizers), and that the input source locale is a non-empty string for an identifier and nil for nil.
// Build: clang -fobjc-arc -framework AppKit appkit-notes-text-editor-selectors.m
// Not covered: recognizing events, writing tools behaviour, the value of the locale string.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface NSTextInputContext (LocaleUnderTest)
+ (NSString *) localeForInputSource: (NSTextInputSourceIdentifier) identifier;
@end

int main(void) {
    @autoreleasepool {
        NSClickGestureRecognizer *click = [[NSClickGestureRecognizer alloc] init];
        CHECK([click numberOfClicksRequired] == 1);
        [click setNumberOfClicksRequired:2];
        CHECK([click numberOfClicksRequired] == 2);
        [click setNumberOfClicksRequired:0];
        CHECK([click numberOfClicksRequired] == 0);

        NSPressGestureRecognizer *press = [[NSPressGestureRecognizer alloc] init];
        CHECK([press minimumPressDuration] == 0.5);
        [press setMinimumPressDuration:0.0];
        CHECK([press minimumPressDuration] == 0.0);
        [press setMinimumPressDuration:1.25];
        CHECK([press minimumPressDuration] == 1.25);

        NSString *locale = [NSTextInputContext localeForInputSource:@"com.apple.keylayout.US"];
        CHECK([locale length] > 0);
        CHECK([NSTextInputContext localeForInputSource:nil] == nil);

        NSTextView *textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)];
        CHECK([textView writingToolsAllowedInputOptions] == 0);
        CHECK([textView mathExpressionCompletionType] == 0);
        [textView setWritingToolsAllowedInputOptions:5];
        [textView setMathExpressionCompletionType:2];
        CHECK([textView writingToolsAllowedInputOptions] == 5);
        CHECK([textView mathExpressionCompletionType] == 2);
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
