// Copyright (C) 2026 Lubos Dolezel
//
// NSScrollView -flashScrollers (public AppKit API): in the overlay style it shows the enabled scrollers for a
// short time and hides them again; a scroller that is not enabled stays hidden; flashing again renews the
// interval; the legacy style keeps its scrollers visible and ignores the call.
// Build: clang -framework AppKit -fobjc-arc appkit-scrollview-flash-scrollers.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static NSScrollView *makeScrollView(NSScrollerStyle style, NSSize documentSize) {
    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 200)];
    [scrollView setHasVerticalScroller: YES];
    [scrollView setHasHorizontalScroller: YES];
    [scrollView setScrollerStyle: style];
    [scrollView setDocumentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, documentSize.width, documentSize.height)]];
    [scrollView tile];
    return scrollView;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        // The document is taller than the view and not wider: only the vertical scroller is enabled.
        NSScrollView *overlay = makeScrollView(NSScrollerStyleOverlay, NSMakeSize(100, 1000));
        CHECK([[overlay verticalScroller] isEnabled]);
        CHECK(![[overlay horizontalScroller] isEnabled]);
        [overlay flashScrollers];
        CHECK(![[overlay verticalScroller] isHidden]);
        CHECK([[overlay horizontalScroller] isHidden]);
        spin(0.3);
        [overlay flashScrollers];
        spin(0.4);
        CHECK(![[overlay verticalScroller] isHidden]);
        spin(0.6);
        CHECK([[overlay verticalScroller] isHidden]);

        NSScrollView *legacy = makeScrollView(NSScrollerStyleLegacy, NSMakeSize(100, 1000));
        BOOL hiddenBefore = [[legacy verticalScroller] isHidden];
        [legacy flashScrollers];
        CHECK([[legacy verticalScroller] isHidden] == hiddenBefore);
        spin(0.8);
        CHECK([[legacy verticalScroller] isHidden] == hiddenBefore);
    }
    if (failures == 0)
        puts("PASS");
    return failures ? 1 : 0;
}
