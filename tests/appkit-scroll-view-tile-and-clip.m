/* Copyright (C) 2026 Lubos Dolezel */

/* -[NSScrollView tile] keeps the scroll position, with or without scrollers, and the backing layer of a clip view
 * masks its sublayers, while the layers of the other views do not. Both as on macOS 26.7.3. */
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];

    static const struct {
        BOOL vertical, horizontal;
        CGFloat height;
    } cases[] = {{NO, NO, 1000}, {YES, NO, 1000}, {NO, YES, 1000}, {NO, NO, 100}, {YES, NO, 100}};

    for (unsigned i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
        [scroll setHasVerticalScroller: cases[i].vertical];
        [scroll setHasHorizontalScroller: cases[i].horizontal];
        [scroll setDocumentView: [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1000, cases[i].height)] autorelease]];
        [scroll tile];
        [[scroll contentView] scrollToPoint: NSMakePoint(50, 200)];
        NSPoint before = [[scroll contentView] bounds].origin;
        [scroll tile];
        expect(NSEqualPoints(before, [[scroll contentView] bounds].origin), "tile keeps the scroll position");
        [scroll release];
    }

    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 340)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [[window contentView] setWantsLayer: YES];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 240)];
    NSView *document = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 1200)] autorelease];
    [scroll setDocumentView: document];
    [[window contentView] addSubview: scroll];

    expect([[[scroll contentView] layer] masksToBounds], "the clip view's layer masks its sublayers");
    expect([document layer] != nil && ![[document layer] masksToBounds], "the document's layer does not");
    expect([scroll layer] != nil && ![[scroll layer] masksToBounds], "the scroll view's layer does not");

    [pool drain];
    return failures != 0;
}
