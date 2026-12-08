// CFLAGS: -framework Foundation -framework AppKit
// -[NSWindow _setKeyViewLoopNeedsRecalc:] is a private selector that a SwiftUI hosting view sends to its window when it
// joins the window (seen at run time). Black-box observation on macOS 26.7.3 (x86_64), with this program: a window
// answers it, and with either flag nothing visible happens to a key view loop that was set by hand, on a window that
// recalculates its loop automatically or not, shown or not (the loop is not rebuilt at once, nor within half a second of
// run loop time, nor by a later nextValidKeyView). The tests below pin that: they fail before the change (the window
// does not answer the selector, so sending it aborts the program) and print the same on macOS.
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#import <objc/message.h>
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

static void spin(NSTimeInterval seconds)
{
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
    while ([end timeIntervalSinceNow] > 0) {
        NSEvent *event = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                               inMode: NSDefaultRunLoopMode dequeue: YES];
        if (event != nil)
            [NSApp sendEvent: event];
    }
}

static NSWindow *makeWindow(NSTextField **fields)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(-30000, -30000, 200, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    for (int i = 0; i < 3; i++) {
        fields[i] = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 150 - 50 * i, 100, 22)] autorelease];
        [[window contentView] addSubview: fields[i]];
    }
    return window;
}

static void sendNeedsRecalc(NSWindow *window, BOOL flag)
{
    ((void (*)(id, SEL, BOOL)) objc_msgSend)(window, sel_registerName("_setKeyViewLoopNeedsRecalc:"), flag);
}

static BOOL isHandLoop(NSTextField **f)
{
    return [f[0] nextKeyView] == f[2] && [f[2] nextKeyView] == f[1] && [f[1] nextKeyView] == f[0];
}

static void scramble(NSTextField **f)
{
    [f[0] setNextKeyView: f[2]];
    [f[2] setNextKeyView: f[1]];
    [f[1] setNextKeyView: f[0]];
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp finishLaunching];

        NSTextField *a[3];
        NSWindow *automatic = makeWindow(a);
        expect([automatic respondsToSelector: sel_registerName("_setKeyViewLoopNeedsRecalc:")], "the window answers the selector");
        if (![automatic respondsToSelector: sel_registerName("_setKeyViewLoopNeedsRecalc:")]) {
            printf("FAILED 1\n");
            return 1;
        }
        [automatic setAutorecalculatesKeyViewLoop: YES];
        [automatic orderFront: nil];
        spin(0.5);
        expect([a[0] nextKeyView] == a[1] && [a[1] nextKeyView] == a[2], "a shown automatic window links its fields top to bottom");
        scramble(a);
        spin(0.3);
        expect(isHandLoop(a), "a loop set by hand on a shown automatic window stays");
        sendNeedsRecalc(automatic, NO);
        spin(0.3);
        expect(isHandLoop(a), "the flag NO changes nothing");
        sendNeedsRecalc(automatic, YES);
        expect(isHandLoop(a), "the flag YES changes nothing at once");
        spin(0.5);
        expect(isHandLoop(a), "nor half a second later");
        expect([a[0] nextValidKeyView] == a[2], "nor does a later nextValidKeyView see another loop");

        NSTextField *m[3];
        NSWindow *manual = makeWindow(m);
        expect(![manual autorecalculatesKeyViewLoop], "autorecalculatesKeyViewLoop is off by default");
        scramble(m);
        sendNeedsRecalc(manual, YES);
        spin(0.3);
        expect(isHandLoop(m), "a manual loop is kept with the flag YES on a window that does not recalculate");
        sendNeedsRecalc(manual, NO);
        spin(0.3);
        expect(isHandLoop(m), "and with the flag NO");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
