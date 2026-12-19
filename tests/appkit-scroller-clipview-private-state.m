// Copyright (C) 2026 Darling Developers
//
// Xcode's DVTMarkedScroller and clip views send the private -[NSScroller _overlayScrollerState] and
// -[NSClipView _isAnimatingScroll], seen as unrecognized selectors in a run of Xcode on Darling. The names
// are from runtime observation; Darling has no overlay scroller state or clip view scroll animation, so
// each answers the neutral 0 or NO. Needs no window server.
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

int main(void) {
    @autoreleasepool {
        NSScroller *scroller = [[NSScroller alloc] initWithFrame: NSMakeRect(0, 0, 15, 100)];
        NSClipView *clip = [[NSClipView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
        SEL overlay = sel_registerName("_overlayScrollerState");
        SEL animating = sel_registerName("_isAnimatingScroll");

        if (![scroller respondsToSelector: overlay]) { fprintf(stderr, "FAIL: unrecognized selector _overlayScrollerState\n"); failures++; }
        else CHECK(((NSInteger (*)(id, SEL)) objc_msgSend)(scroller, overlay) == 0);
        if (![clip respondsToSelector: animating]) { fprintf(stderr, "FAIL: unrecognized selector _isAnimatingScroll\n"); failures++; }
        else CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(clip, animating) & 0xff) == 0);
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
