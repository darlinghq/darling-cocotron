// CFLAGS: -framework Foundation -framework AppKit
// Copyright (C) 2026 Lubos Dolezel
//
// The uniform, sequential and reverse sequential autoresizing styles only resize columns with
// NSTableColumnAutoresizingMask, as the documentation of the mask and of the styles says.
//
// Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

static NSScrollView *scroll;
static NSTableView *table;

// Three columns 100 wide that fill the visible width; autos has one character per column, 'a' for auto-resizable
static void make(NSTableViewColumnAutoresizingStyle style, const char *autos)
{
    table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    [table setIntercellSpacing: NSMakeSize(0, 0)];
    for (int i = 0; i < 3; i++) {
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: [NSString stringWithFormat: @"c%d", i]]
                autorelease];
        [column setMinWidth: 20];
        [column setWidth: 100];
        [column setResizingMask: autos[i] == 'a' ? NSTableColumnAutoresizingMask : NSTableColumnUserResizingMask];
        [table addTableColumn: column];
    }
    [table setColumnAutoresizingStyle: style];
    scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)] autorelease];
    [scroll setDocumentView: table];
    [scroll setFrameSize: NSMakeSize(300, 200)];
}

static NSTableColumn *column(int i)
{
    return [[table tableColumns] objectAtIndex: i];
}

static BOOL widths(CGFloat a, CGFloat b, CGFloat c)
{
    return fabs([column(0) width] - a) < 0.5 && fabs([column(1) width] - b) < 0.5 && fabs([column(2) width] - c) < 0.5;
}

static void resize(CGFloat width)
{
    [scroll setFrameSize: NSMakeSize(width, 200)];
}

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    make(NSTableViewUniformColumnAutoresizingStyle, "-a-");
    expect(widths(100, 100, 100), "the columns start at their widths");
    resize(360);
    expect(widths(100, 160, 100), "uniform: only the auto column grows");
    resize(330);
    expect(widths(100, 130, 100), "uniform: only the auto column shrinks");

    make(NSTableViewSequentialColumnAutoresizingStyle, "a-a");
    resize(360);
    expect(widths(100, 100, 160), "sequential: the last auto column takes the change");
    make(NSTableViewSequentialColumnAutoresizingStyle, "aa-");
    resize(360);
    expect(widths(100, 160, 100), "sequential: a fixed last column is passed over");
    make(NSTableViewReverseSequentialColumnAutoresizingStyle, "-aa");
    resize(360);
    expect(widths(100, 160, 100), "reverse sequential: a fixed first column is passed over");
    resize(240);
    expect(widths(100, 40, 100), "reverse sequential: only auto columns shrink");

    make(NSTableViewUniformColumnAutoresizingStyle, "-a-");
    [column(1) setMaxWidth: 120];
    resize(360);
    expect(widths(100, 120, 100), "an auto column stops at its maximum and no fixed one takes over");
    make(NSTableViewSequentialColumnAutoresizingStyle, "a-a");
    [column(2) setMaxWidth: 120];
    resize(360);
    expect(widths(140, 100, 120), "the next auto column takes what one at its maximum cannot");

    const NSTableViewColumnAutoresizingStyle styles[] = {NSTableViewUniformColumnAutoresizingStyle,
                                                         NSTableViewSequentialColumnAutoresizingStyle,
                                                         NSTableViewReverseSequentialColumnAutoresizingStyle};
    for (int i = 0; i < 3; i++) {
        make(styles[i], "---");
        resize(360);
        expect(widths(100, 100, 100), "with every column fixed nothing grows");
        resize(270);
        resize(360);
        [column(1) setResizingMask: NSTableColumnAutoresizingMask];
        expect(widths(100, 100, 100), "changing a mask moves nothing");
    }

    // A table laid out before it has columns: the clip view starts at width 0 and grows while there are none
    table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 0, 200)] autorelease];
    [table setIntercellSpacing: NSMakeSize(0, 0)];
    [table setColumnAutoresizingStyle: NSTableViewUniformColumnAutoresizingStyle];
    scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 0, 200)] autorelease];
    [scroll setDocumentView: table];
    resize(200);
    for (int i = 0; i < 2; i++) {
        NSTableColumn *added = [[[NSTableColumn alloc] initWithIdentifier: [NSString stringWithFormat: @"a%d", i]]
                autorelease];
        [added setWidth: 50];
        [table addTableColumn: added];
    }
    resize(400);
    expect(fabs([column(0) width] - 200) < 0.5 && fabs([column(1) width] - 200) < 0.5,
           "columns added later fill the grown clip view");

    [pool drain];
    if (failures)
        printf("FAILED %d\n", failures);
    else
        printf("ALL PASSED\n");
    return failures != 0;
}
