// CFLAGS: -framework Foundation -framework AppKit
// -[NSWindow _setKeyViewLoopNeedsRecalc:] is a private selector that a SwiftUI hosting view sends to its window when it
// joins the window (observed at run time). It asks for a new key view loop: a window with autorecalculatesKeyViewLoop
// builds it (the documented geometric order, top to bottom) the next time somebody asks a view for its neighbour; a
// window without it (the default) keeps a manual loop untouched; NO changes nothing. The meaning is inferred from the
// selector name and the documentation of -recalculateKeyViewLoop; not compared with macOS.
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

static NSTextField *addField(NSWindow *window, CGFloat y)
{
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, y, 100, 22)] autorelease];
    [[window contentView] addSubview: field];
    return field;
}

static NSWindow *makeWindow(void)
{
    return [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 200)
                                       styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
}

static void send(NSWindow *window, BOOL flag)
{
    ((void (*)(id, SEL, BOOL)) objc_msgSend)(window, sel_registerName("_setKeyViewLoopNeedsRecalc:"), flag);
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSWindow *automatic = makeWindow();
        expect([automatic respondsToSelector: sel_registerName("_setKeyViewLoopNeedsRecalc:")], "the window answers the selector");
        if (![automatic respondsToSelector: sel_registerName("_setKeyViewLoopNeedsRecalc:")]) {
            printf("FAILED 1\n");
            return 1;
        }
        // the fields join the window while it does not recalculate on its own, so no loop is built yet
        NSTextField *top = addField(automatic, 150), *middle = addField(automatic, 100), *bottom = addField(automatic, 50);
        [automatic setAutorecalculatesKeyViewLoop: YES];
        expect([top nextValidKeyView] != middle, "before the request the fields are not linked in geometric order");
        send(automatic, NO);
        expect([top nextValidKeyView] != middle, "the flag NO changes nothing");
        send(automatic, YES);
        expect([top nextValidKeyView] == middle, "the flag YES on an automatic window links the top field to the middle one");
        expect([middle nextValidKeyView] == bottom, "and the middle one to the bottom one");
        expect([bottom nextValidKeyView] == top, "and the loop closes");

        NSWindow *manual = makeWindow();
        expect(![manual autorecalculatesKeyViewLoop], "autorecalculatesKeyViewLoop is off by default");
        NSTextField *a = addField(manual, 150), *b = addField(manual, 100), *c = addField(manual, 50);
        [a setNextKeyView: c];
        [c setNextKeyView: b];
        [b setNextKeyView: a];
        send(manual, YES);
        expect([a nextKeyView] == c && [c nextKeyView] == b && [b nextKeyView] == a, "a manual loop is kept when the window does not recalculate");
        send(manual, NO);
        expect([a nextKeyView] == c && [c nextKeyView] == b && [b nextKeyView] == a, "and with the flag NO");
    }
    if (failures == 0) {
        printf("ALL PASSED\n");
        return 0;
    }
    printf("FAILED %d\n", failures);
    return 1;
}
