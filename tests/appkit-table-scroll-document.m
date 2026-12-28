// -[NSTableView scrollToBeginningOfDocument:] and scrollToEndOfDocument:.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

#define CHECK(cond)                                                            \
    do {                                                                       \
        if (!(cond)) {                                                         \
            fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond);            \
            failures++;                                                        \
        }                                                                      \
    } while (0)

@interface Rows : NSObject <NSTableViewDataSource> {
  @public
    NSInteger count;
}
@end

@implementation Rows
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return count;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return @"x";
}
@end

static void run(NSWindow *window, NSInteger rows, BOOL header, BOOL insets) {
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    [scroll setHasVerticalScroller: YES];
    [scroll setHasHorizontalScroller: YES];
    [scroll setScrollerStyle: NSScrollerStyleOverlay];
    if (insets) {
        [scroll setAutomaticallyAdjustsContentInsets: NO];
        [scroll setContentInsets: NSEdgeInsetsMake(10, 0, 20, 0)];
    }

    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)] autorelease];
    if (@available(macOS 11, *))
        [table setStyle: NSTableViewStylePlain];
    [table setColumnAutoresizingStyle: NSTableViewNoColumnAutoresizing];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
    [column setWidth: 400];
    [table addTableColumn: column];
    if (!header)
        [table setHeaderView: nil];
    Rows *source = [[[Rows alloc] init] autorelease];
    source->count = rows;
    [table setDataSource: source];
    [scroll setDocumentView: table];
    [[window contentView] addSubview: scroll];
    [table reloadData];
    [scroll layoutSubtreeIfNeeded];
    if (rows > 6)
        [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 5] byExtendingSelection: NO];

    NSClipView *clip = [scroll contentView];
    CGFloat top = [clip bounds].origin.y;
    if (insets)
        top = -10;
    [clip scrollToPoint: NSMakePoint(100, 300)];
    CHECK([clip bounds].origin.x == 100);

    [table scrollToBeginningOfDocument: nil];
    CHECK([clip bounds].origin.x == 100);
    CHECK([clip bounds].origin.y == top);
    CHECK(NSMinY([table visibleRect]) <= NSMinY([table rectOfRow: 0]));

    [table scrollToEndOfDocument: nil];
    CHECK([clip bounds].origin.x == 100);
    if (rows > 6) {
        CGFloat bottom = NSMaxY([table frame]) + (insets ? 20 : 0) - [clip bounds].size.height;
        CHECK([clip bounds].origin.y == bottom);
        CHECK([table selectedRow] == 5 && [[table selectedRowIndexes] count] == 1);
    } else {
        CHECK([clip bounds].origin.y == top);
    }

    CHECK(![scroll respondsToSelector: @selector(scrollToBeginningOfDocument:)]);
    [scroll removeFromSuperview];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 240)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO] autorelease];
        run(window, 100, NO, NO);
        run(window, 100, YES, NO);
        run(window, 100, NO, YES);
        run(window, 2, YES, NO);

        NSTableView *detached = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        [detached scrollToBeginningOfDocument: nil];
        [detached scrollToEndOfDocument: nil];
    }
    if (failures == 0)
        printf("PASS: appkit-table-scroll-document\n");
    return failures ? 1 : 0;
}
