// CFLAGS: -framework Foundation -framework AppKit
// Xcode's workspace window is sent -_fullScreenPresentationOptions, -_setFullScreenPresentationOptions:,
// -_setTabbedFullHeightSidebarsAreIndependent:, -setShowsContentSeparator:forEdge: and
// -setPrefersFullWidthTitlebarWhenAccessoriesVisible: while it is shown (seen as unrecognized selectors at run time).
// The meanings are inferred from the names. The presentation options read back as set (zero by default); the other
// three are accepted. Needs no window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *what) {
    fprintf(stderr, "%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
}

int main(void) {
    @autoreleasepool {
        NSWindow *w = [NSWindow alloc];
        SEL get = NSSelectorFromString(@"_fullScreenPresentationOptions");
        SEL set = NSSelectorFromString(@"_setFullScreenPresentationOptions:");
        SEL indep = NSSelectorFromString(@"_setTabbedFullHeightSidebarsAreIndependent:");
        SEL sep = NSSelectorFromString(@"setShowsContentSeparator:forEdge:");
        SEL full = NSSelectorFromString(@"setPrefersFullWidthTitlebarWhenAccessoriesVisible:");
        SEL all[] = {get, set, indep, sep, full};
        const char *names[] = {"_fullScreenPresentationOptions", "_setFullScreenPresentationOptions:",
            "_setTabbedFullHeightSidebarsAreIndependent:", "setShowsContentSeparator:forEdge:",
            "setPrefersFullWidthTitlebarWhenAccessoriesVisible:"};
        BOOL allThere = YES;
        for (int i = 0; i < 5; i++) {
            if (![w respondsToSelector: all[i]]) { fprintf(stderr, "FAIL: %s: unrecognized selector\n", names[i]); allThere = NO; failures++; }
        }
        if (!allThere) return 1;
        NSUInteger (*getter)(id, SEL) = (NSUInteger (*)(id, SEL)) [w methodForSelector: get];
        expect(getter(w, get) == 0, "options are zero by default");
        void (*setter)(id, SEL, NSUInteger) = (void (*)(id, SEL, NSUInteger)) [w methodForSelector: set];
        setter(w, set, NSApplicationPresentationAutoHideToolbar | NSApplicationPresentationAutoHideMenuBar);
        expect(getter(w, get) == (NSApplicationPresentationAutoHideToolbar | NSApplicationPresentationAutoHideMenuBar), "options read back as set");
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(w, indep, YES);
        ((void (*)(id, SEL, BOOL, NSRectEdge)) objc_msgSend)(w, sep, YES, NSRectEdgeMinY);
        ((void (*)(id, SEL, BOOL)) objc_msgSend)(w, full, YES);
    }
    return failures ? 1 : 0;
}
