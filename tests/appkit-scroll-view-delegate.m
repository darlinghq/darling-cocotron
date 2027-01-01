// Copyright (C) 2026 Darling Developers
//
// Xcode's source editor sends -[NSScrollView setDelegate:] to its scroll view (seen as an unrecognized selector
// that ends Xcode on Darling when a project opens); the name is from runtime observation. The delegate is kept
// for the getter and not retained. Needs no window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static id get(id view) { return ((id (*)(id, SEL)) objc_msgSend)(view, sel_registerName("delegate")); }
static void set(id view, id delegate) { ((void (*)(id, SEL, id)) objc_msgSend)(view, sel_registerName("setDelegate:"), delegate); }

int main(void) {
    @autoreleasepool {
        NSScrollView *one = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        NSScrollView *two = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];

        if (![one respondsToSelector: sel_registerName("setDelegate:")] || ![one respondsToSelector: sel_registerName("delegate")]) {
            fprintf(stderr, "FAIL: unrecognized selector setDelegate:\n");
            return 1;
        }
        NSObject *delegate = [NSObject new];
        NSUInteger before = [delegate retainCount];
        CHECK(get(one) == nil);
        set(one, delegate);
        CHECK(get(one) == delegate);
        CHECK(get(two) == nil);
        CHECK([delegate retainCount] == before);
        set(one, nil);
        CHECK(get(one) == nil);
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
