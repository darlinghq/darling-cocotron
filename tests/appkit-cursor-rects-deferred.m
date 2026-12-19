/*
 Licensed under the MIT license, the same as the rest of this project.
*/
// CFLAGS: -framework Foundation -framework AppKit
// A view that changes its frame, or joins a view, does not make its window send -resetCursorRects at once: the window
// collects the views that changed and resets the cursor rects of their subtrees once, when the run loop turn ends.
// Evidence: black-box probe X12b on macOS 26.1, an off-screen borderless window that is not key, views A > B > C that count
// -resetCursorRects. Steps 2 and 3: [B setFrameSize:] resets nothing at once; after 0.2 s of run loop B and C were reset
// once each, A not. Step 5: ten setFrameSize: calls on B gave one reset each on B and C. Step 6: [A addSubview: D] reset
// nothing at once; later A, B, C and D once each. Step 7: [window resetCursorRects] is synchronous, every view once.
// -invalidateCursorRectsForView: on its own is not asserted: the probe saw no reset for it within 0.2 s on a non-key window.
// Step 6 adds a view D that has a subview E: D and E are each reset once, not twice.
// Prints PASS or FAIL per row; the exit code is 1 on any FAIL.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;

@interface CountView : NSView {
  @public
    int resets;
}
@end
@implementation CountView
- (void) resetCursorRects {
    resets++;
    [super resetCursorRects];
}
@end

static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

static void spin(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: seconds]];
}

static CountView *makeView(void) {
    return [[[CountView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)] autorelease];
}

static void clear(CountView *a, CountView *b, CountView *c, CountView *d) {
    a->resets = b->resets = c->resets = 0;
    if (d != nil)
        d->resets = 0;
}

static void checkCounts(const char *row, CountView *a, int ea, CountView *b, int eb, CountView *c, int ec, CountView *d, int ed) {
    BOOL ok = a->resets == ea && b->resets == eb && c->resets == ec && (d == nil || d->resets == ed);
    expect(ok, "%s: A=%d B=%d C=%d D=%d, expected A=%d B=%d C=%d D=%d", row, a->resets, b->resets, c->resets,
           d != nil ? d->resets : 0, ea, eb, ec, ed);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-10000, -10000, 400, 300)
                                                       styleMask: NSWindowStyleMaskBorderless
                                                         backing: NSBackingStoreBuffered
                                                           defer: NO];
        [window setReleasedWhenClosed: NO];
        CountView *a = makeView(), *b = makeView(), *c = makeView();
        [window setContentView: a];
        [a addSubview: b];
        [b addSubview: c];
        [window orderFront: nil];
        spin(0.5);
        expect(![window isKeyWindow], "the window is not key");

        // Steps 2 and 3
        clear(a, b, c, nil);
        [b setFrameSize: NSMakeSize(100, 100)];
        checkCounts("setFrameSize immediately", a, 0, b, 0, c, 0, nil, 0);
        spin(0.2);
        checkCounts("setFrameSize after the run loop", a, 0, b, 1, c, 1, nil, 0);

        // Step 5
        clear(a, b, c, nil);
        for (int i = 0; i < 10; i++)
            [b setFrameSize: NSMakeSize(100 + i, 100)];
        checkCounts("ten setFrameSize immediately", a, 0, b, 0, c, 0, nil, 0);
        spin(0.2);
        checkCounts("ten setFrameSize coalesce after the run loop", a, 0, b, 1, c, 1, nil, 0);

        // Step 6
        CountView *d = makeView(), *e = makeView();
        [d addSubview: e];
        clear(a, b, c, d);
        e->resets = 0;
        [a addSubview: d];
        checkCounts("addSubview immediately", a, 0, b, 0, c, 0, d, 0);
        spin(0.2);
        checkCounts("addSubview after the run loop", a, 1, b, 1, c, 1, d, 1);
        expect(e->resets == 1, "addSubview of a view with a subview resets that subview once: E=%d, expected 1", e->resets);

        // Step 7
        clear(a, b, c, d);
        [window resetCursorRects];
        checkCounts("resetCursorRects is synchronous", a, 1, b, 1, c, 1, d, 1);

        [window close];
        [window release];
    }
    printf(failures == 0 ? "ALL PASSED\n" : "FAILED %d\n", failures);
    return failures == 0 ? 0 : 1;
}
