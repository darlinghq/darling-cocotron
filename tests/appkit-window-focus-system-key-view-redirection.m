// CFLAGS: -framework Foundation -framework AppKit
// Xcode's Welcome and other windows are sent the private -[NSWindow _wantsFocusSystem] and
// -[NSWindow _keyViewRedirectionDisabled] while they are shown (seen as unrecognized selectors at run time). The
// meanings are inferred from the names; Darling uses the classic key view loop, so both answer NO. Needs no window server.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int checkNo(NSWindow *w, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (![w respondsToSelector: sel]) { fprintf(stderr, "FAIL: %s: unrecognized selector\n", [name UTF8String]); return 1; }
    BOOL (*get)(id, SEL) = (BOOL (*)(id, SEL)) [w methodForSelector: sel];
    if (get(w, sel)) { fprintf(stderr, "FAIL: %s: expected NO\n", [name UTF8String]); return 1; }
    fprintf(stderr, "PASS: %s\n", [name UTF8String]);
    return 0;
}

int main(void) {
    int failures = 0;
    @autoreleasepool {
        NSWindow *w = [NSWindow alloc];
        failures += checkNo(w, @"_wantsFocusSystem");
        failures += checkNo(w, @"_keyViewRedirectionDisabled");
    }
    return failures ? 1 : 0;
}
