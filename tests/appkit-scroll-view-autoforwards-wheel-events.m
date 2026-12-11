// Copyright (C) 2026 Darling Developers
//
// Xcode sends -[NSScrollView setAutoforwardsScrollWheelEvents:] (seen as an unrecognized selector in a run
// of Xcode on Darling); the name is from runtime observation. The value is stored and read back. Needs no
// window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        SEL set = sel_registerName("setAutoforwardsScrollWheelEvents:");
        SEL get = sel_registerName("autoforwardsScrollWheelEvents");

        if (![sv respondsToSelector: set] || ![sv respondsToSelector: get]) {
            fprintf(stderr, "FAIL: unrecognized selector setAutoforwardsScrollWheelEvents:\n"); failures++;
        } else {
            CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(sv, get) & 0xff) == 0);
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(sv, set, YES);
            CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(sv, get) & 0xff) == 1);
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(sv, set, NO);
            CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(sv, get) & 0xff) == 0);
        }
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
