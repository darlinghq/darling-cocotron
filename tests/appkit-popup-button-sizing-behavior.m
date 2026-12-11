// Copyright (C) 2026 Darling Developers
//
// SwiftUI's popup button adaptor sends -[NSPopUpButton setSizingBehavior:] (seen as an unrecognized selector
// in a run of Xcode on Darling); the name is from runtime observation. The value is stored and read back.
// Needs no window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 100, 20) pullsDown: NO];
        SEL set = sel_registerName("setSizingBehavior:");
        SEL get = sel_registerName("sizingBehavior");

        if (![b respondsToSelector: set] || ![b respondsToSelector: get]) {
            fprintf(stderr, "FAIL: unrecognized selector setSizingBehavior:\n"); failures++;
        } else {
            CHECK(((NSInteger (*)(id, SEL)) objc_msgSend)(b, get) == 0);
            ((void (*)(id, SEL, NSInteger)) objc_msgSend)(b, set, 2);
            CHECK(((NSInteger (*)(id, SEL)) objc_msgSend)(b, get) == 2);
        }
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
