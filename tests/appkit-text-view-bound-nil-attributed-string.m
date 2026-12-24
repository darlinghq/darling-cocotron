// Copyright (C) 2026 Lubos Dolezel
//
// Guest test: an NSTextView whose attributedString binding gives nil (a nil model value, at binding time and after a
// change) shows no text, as on macOS 26.7.3 (x86_64), where the same program prints the same results. No ARC.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface TextModel : NSObject {
    NSAttributedString *_text;
}
@property (copy) NSAttributedString *text;
@end

@implementation TextModel
@synthesize text = _text;
- (void)dealloc
{
    [_text release];
    [super dealloc];
}
@end

static int failed;

static void expect(const char *name, NSTextView *view, const char *expected)
{
    const char *got = [[view string] UTF8String];
    BOOL ok = strcmp(got, expected) == 0;
    printf("%s: %s ('%s')\n", ok ? "PASS" : "FAIL", name, got);
    if (!ok)
        failed = 1;
}

int main(void)
{
    @autoreleasepool {
        TextModel *model = [[TextModel new] autorelease];
        NSTextView *view = [[[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)] autorelease];
        [view setString:@"before"];

        [view bind:NSAttributedStringBinding toObject:model withKeyPath:@"text" options:nil];
        expect("binding to a nil value empties the text", view, "");

        model.text = [[[NSAttributedString alloc] initWithString:@"hello"] autorelease];
        expect("a value set on the model is shown", view, "hello");

        model.text = nil;
        expect("the model's value going back to nil empties the text", view, "");

        [view unbind:NSAttributedStringBinding];
    }
    printf(failed ? "FAILED\n" : "ALL PASSED\n");
    return failed;
}
