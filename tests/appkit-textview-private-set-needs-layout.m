// CFLAGS: -framework Foundation -framework AppKit
//
// -[NSTextView _setNeedsLayout] (private, no argument) is implemented on NSTextView only, not on NSText or NSView. It sends
// the public -setNeedsLayout: with YES once, so a subclass override sees it; layout is not run at once, only by the next
// layout pass. Apple Notes' NSTextView subclass is sent it from a main-queue block and died on the unrecognized selector.
// Evidence: black-box observation on macOS 26.1 (tier 2, probe P41).
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <stdarg.h>
#include <stdio.h>

static int failures;
static void expect(BOOL ok, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void expect(BOOL ok, const char *format, ...)
{
    va_list ap;
    va_start(ap, format);
    printf("%s ", ok ? "PASS" : "FAIL");
    vprintf(format, ap);
    printf("\n");
    va_end(ap);
    if (!ok)
        failures++;
}

@interface RecordingTextView : NSTextView {
  @public
    int setCalls, yesCalls, layoutCalls;
}
@end
@implementation RecordingTextView
- (void) setNeedsLayout: (BOOL) flag
{
    setCalls++;
    if (flag)
        yesCalls++;
    [super setNeedsLayout: flag];
}
- (void) layout
{
    layoutCalls++;
    [super layout];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        SEL sel = NSSelectorFromString(@"_setNeedsLayout");
        expect([NSTextView instancesRespondToSelector: sel], "NSTextView responds to _setNeedsLayout");
        expect(![NSView instancesRespondToSelector: sel], "NSView does not respond to _setNeedsLayout");
        expect(![NSText instancesRespondToSelector: sel], "NSText does not respond to _setNeedsLayout");
        expect(![NSTextView instancesRespondToSelector: NSSelectorFromString(@"_setNeedsLayout:")],
               "there is no _setNeedsLayout: with an argument");

        NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: YES];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
        RecordingTextView *view = [[RecordingTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
        [scroll setDocumentView: view];
        [[window contentView] addSubview: scroll];
        [window layoutIfNeeded];
        view->setCalls = view->yesCalls = view->layoutCalls = 0;
        [view setNeedsLayout: NO];
        view->setCalls = 0;
        expect(![view needsLayout], "setup: the view does not need layout");

        [view performSelector: sel];
        expect(view->setCalls == 1 && view->yesCalls == 1, "setNeedsLayout: was called once with YES (%d calls, %d YES)",
               view->setCalls, view->yesCalls);
        expect([view needsLayout], "needsLayout is YES after it");
        expect(view->layoutCalls == 0, "layout was not called at once (%d calls)", view->layoutCalls);

        [window layoutIfNeeded];
        expect(![view needsLayout], "needsLayout is NO after the window's layoutIfNeeded");
        expect(view->layoutCalls == 1, "layout ran once (%d calls)", view->layoutCalls);
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
