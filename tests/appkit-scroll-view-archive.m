// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// A scroll view survives a keyed archive round trip with its clip view, document view and settings, so a view holding
// one, such as a collection view item's prototype, can be copied.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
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
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(5, 6, 120, 80)] autorelease];
    [scroll setHasVerticalScroller: YES];
    [scroll setBorderType: NSBezelBorder];
    [scroll setVerticalLineScroll: 7];
    NSView *document = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 90, 300)] autorelease];
    [scroll setDocumentView: document];

    [[scroll verticalScroller] setControlSize: NSControlSizeSmall];
    [scroll setHasHorizontalRuler: YES];
    [scroll setRulersVisible: YES];
    [scroll tile];
    NSUInteger subviews = [[scroll subviews] count];

    NSScrollView *copy = [NSKeyedUnarchiver unarchiveObjectWithData:
                              [NSKeyedArchiver archivedDataWithRootObject: scroll]];
    expect(copy != nil && NSEqualRects([copy frame], [scroll frame]), "the frame is kept");
    expect([copy hasVerticalScroller] && ![copy hasHorizontalScroller] && [copy borderType] == NSBezelBorder &&
           [copy verticalLineScroll] == 7, "the settings are kept");
    NSUInteger rulers = 0;
    for (NSView *view in [copy subviews])
        if ([view isKindOfClass: [NSRulerView class]])
            rulers++;
    expect([[copy subviews] count] == subviews - 1 && rulers == 0, "the subviews are kept, without a stray ruler");
    expect([[scroll subviews] count] == subviews, "the archived view keeps its ruler");
    expect([[copy verticalScroller] controlSize] == NSControlSizeSmall, "the scroller's control size is kept");
    expect([copy documentView] != nil && [copy documentView] != document &&
           NSEqualSizes([[copy documentView] frame].size, [document frame].size), "the document view is copied");
    expect([[copy verticalScroller] target] == copy, "the scroller drives the copy");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
