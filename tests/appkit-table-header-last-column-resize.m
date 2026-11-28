// Copyright (C) 2026 Lubos Dolezel
//
// The right edge of the last column of a table header can be dragged to resize that column, like the edges between
// columns (the documented column resizing by dragging the header's column dividers). The scroll view grows its
// scrolling range when the columns get wider than it.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdarg.h>

static int failures;

static void fail(const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    fprintf(stderr, "FAIL ");
    vfprintf(stderr, format, ap);
    fprintf(stderr, "\n");
    va_end(ap);
    failures++;
}

@interface Rows : NSObject
@end
@implementation Rows
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table { return 3; }
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return @"v";
}
@end

static NSWindow *window;
static int eventNumber = 1;

static NSEvent *mouse(NSEventType type, NSPoint location, NSTimeInterval time) {
    return [NSEvent mouseEventWithType: type
                              location: location
                         modifierFlags: 0
                             timestamp: time
                          windowNumber: [window windowNumber]
                               context: nil
                           eventNumber: eventNumber++
                            clickCount: 1
                              pressure: 1];
}

// Presses at `from`, moves in steps to `to` (window coordinates), releases there
static void drag(NSPoint from, NSPoint to) {
    NSTimeInterval time = [NSDate timeIntervalSinceReferenceDate];
    NSEvent *down = mouse(NSLeftMouseDown, from, time);

    for (int i = 1; i <= 8; i++)
        [NSApp postEvent: mouse(NSLeftMouseDragged,
                                NSMakePoint(from.x + (to.x - from.x) * i / 8, from.y), time + 0.01 * i)
                 atStart: NO];
    [NSApp postEvent: mouse(NSLeftMouseUp, to, time + 0.2) atStart: NO];
    [NSApp sendEvent: down];
}

static NSPoint edgeOfColumn(NSTableView *table, NSInteger column) {
    NSTableHeaderView *header = (NSTableHeaderView *) [table headerView];
    NSRect rect = [header convertRect: [header headerRectOfColumn: column] toView: nil];

    // inside the grab zone: it starts two points before the column's right edge
    return NSMakePoint(NSMaxX(rect), NSMidY(rect));
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                             styleMask: NSWindowStyleMaskTitled
                                               backing: NSBackingStoreBuffered
                                                 defer: NO];
        Rows *rows = [[Rows new] autorelease];
        NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        for (int i = 0; i < 3; i++) {
            NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: [NSString stringWithFormat: @"c%d", i]]
                    autorelease];
            [column setWidth: 100];
            [column setMinWidth: 40];
            [table addTableColumn: column];
        }
        [table setDataSource: (id) rows];
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 300)] autorelease];
        [scroll setHasVerticalScroller: YES];
        [scroll setHasHorizontalScroller: YES];
        [scroll setDocumentView: table];
        [window setContentView: scroll];
        [window makeKeyAndOrderFront: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];

        NSTableColumn *last = [[table tableColumns] lastObject];
        NSPoint edge = edgeOfColumn(table, 2);

        // Reference: an edge between columns resizes the column before it
        NSPoint middle = edgeOfColumn(table, 0);
        drag(NSMakePoint(middle.x - 1, middle.y), NSMakePoint(middle.x + 29, middle.y));
        if (fabs([[[table tableColumns] objectAtIndex: 0] width] - 130) > 4)
            fail("column 0 is %g wide after dragging its edge 30 points, expected about 130",
                 [[[table tableColumns] objectAtIndex: 0] width]);

        edge = edgeOfColumn(table, 2);
        drag(NSMakePoint(edge.x - 1, edge.y), NSMakePoint(edge.x + 39, edge.y));
        if (fabs([last width] - 140) > 4)
            fail("last column is %g wide after dragging its right edge 40 points, expected about 140", [last width]);

        // The columns may become wider than the clip view: the table follows, so that they can be scrolled to
        edge = edgeOfColumn(table, 2);
        drag(NSMakePoint(edge.x - 1, edge.y), NSMakePoint(edge.x + 600, edge.y));
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
        if ([last width] < 600)
            fail("last column is %g wide after dragging its right edge 600 points, expected at least 600", [last width]);
        if (NSWidth([table frame]) < [[[table tableColumns] objectAtIndex: 0] width] + [last width])
            fail("the table is %g wide, narrower than its columns", NSWidth([table frame]));

        // A column that cannot be resized keeps its width
        [last setResizingMask: NSTableColumnNoResizing];
        [last setWidth: 100];
        edge = edgeOfColumn(table, 2);
        drag(NSMakePoint(edge.x - 1, edge.y), NSMakePoint(edge.x + 39, edge.y));
        if ([last width] != 100)
            fail("last column without resizing mask is %g wide after a drag, expected 100", [last width]);
    }
    if (failures) {
        printf("FAIL (%d)\n", failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
