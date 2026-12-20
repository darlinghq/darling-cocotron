// Copyright (C) 2026 Darling Developers
//
// Xcode's DVTMarkedScroller and clip views send the private -[NSScroller _overlayScrollerState],
// -[NSClipView _isAnimatingScroll] and -[NSClipView _setCanAnimateScrolls:], seen as unrecognized selectors
// in a run of Xcode on Darling. The names are from runtime observation; Darling has no overlay scroller
// state or clip view scroll animation, so the getters answer the neutral 0 or NO and the setter is accepted
// without effect. Needs a window server: creating an NSClipView initialises the dynamic system colours,
// which reaches +[NSDisplay currentDisplay]. A bare Xvfb is enough, as the test opens no window of its own.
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
        SEL setCanAnimate = sel_registerName("_setCanAnimateScrolls:");

        if (![scroller respondsToSelector: overlay]) { fprintf(stderr, "FAIL: unrecognized selector _overlayScrollerState\n"); failures++; }
        else CHECK(((NSInteger (*)(id, SEL)) objc_msgSend)(scroller, overlay) == 0);
        BOOL hasAnimating = [clip respondsToSelector: animating];
        if (!hasAnimating) { fprintf(stderr, "FAIL: unrecognized selector _isAnimatingScroll\n"); failures++; }
        else CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(clip, animating) & 0xff) == 0);
        if (![clip respondsToSelector: setCanAnimate]) { fprintf(stderr, "FAIL: unrecognized selector _setCanAnimateScrolls:\n"); failures++; }
        else {
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(clip, setCanAnimate, YES);
            if (hasAnimating) CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(clip, animating) & 0xff) == 0);
            ((void (*)(id, SEL, BOOL)) objc_msgSend)(clip, setCanAnimate, NO);
            if (hasAnimating) CHECK((((BOOL (*)(id, SEL)) objc_msgSend)(clip, animating) & 0xff) == 0);
        }
    }
    if (failures == 0) fprintf(stderr, "PASS\n");
    return failures != 0;
}
