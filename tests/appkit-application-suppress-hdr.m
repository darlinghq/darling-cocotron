// Copyright (C) 2026 Darling Developers
//
// -[NSApplication applicationShouldSuppressHighDynamicRangeContent] is documented (a BOOL that says whether
// HDR content should be suppressed by policy). Darling has no HDR policy, so it is NO. SwiftUI sends the shorter
// -applicationShouldSuppressHDRContent to the application (seen on Xcode's IDEApplication, darlinghq/darling#1733);
// that name must answer the same value instead of raising unrecognized selector.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        // Needs no window server: the answers do not depend on application state, so an allocated, uninitialised
        // instance is enough (sharedApplication would connect to a display).
        NSApplication *app = [NSApplication alloc];
        SEL shortName = NSSelectorFromString(@"applicationShouldSuppressHDRContent");
        CHECK([app respondsToSelector: @selector(applicationShouldSuppressHighDynamicRangeContent)]);
        CHECK([app applicationShouldSuppressHighDynamicRangeContent] == NO);
        CHECK([app respondsToSelector: shortName]);
        BOOL (*send)(id, SEL) = (BOOL (*)(id, SEL)) [app methodForSelector: shortName];
        CHECK(send != NULL && send(app, shortName) == NO);
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
