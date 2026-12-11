// Copyright (C) 2026 Darling Developers
//
// SwiftUI's NSHostingView sends the private -[NSWindow showsWindowSharingTitlebarButton] while inferring its
// environment (seen as an unrecognized selector, darlinghq/darling#1733). Darling has no window sharing, so
// the answer is NO. Needs no window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSWindow *w = [NSWindow alloc];
        SEL sel = NSSelectorFromString(@"showsWindowSharingTitlebarButton");
        if (![w respondsToSelector: sel]) { fprintf(stderr, "FAIL: unrecognized selector\n"); return 1; }
        BOOL (*shows)(id, SEL) = (BOOL (*)(id, SEL)) [w methodForSelector: sel];
        if (shows(w, sel)) { fprintf(stderr, "FAIL: expected NO\n"); return 1; }
        fprintf(stderr, "PASS\n");
    }
    return 0;
}
