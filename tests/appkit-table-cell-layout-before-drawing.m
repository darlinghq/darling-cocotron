// CFLAGS: -framework Foundation -framework AppKit
//
// The rows a view-based table shows are laid out before it draws: a subview centred by a constraint is centred after one
// -displayIfNeeded, without a turn of the run loop, also in rows a scroll or a resize brings into view; and what a cell view's
// -layout changes (row heights, the rows) is drawn in that same display.
//
// Needs a display. Prints PASS or FAIL lines, then ALL PASSED or FAILED n.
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

@interface Cell : NSView {
@public
    NSView *label;
    int draws, willDraws;
}
@end

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSInteger rows;
    CGFloat height;
    // what the first -layout of a cell view does
    BOOL shorten, reload, changed;
    NSTableView *table;
    Cell *cells[64];
    NSInteger nilAsks; // for the column the delegate has no view for
}
- (void) cellDidLayOut;
@end

@implementation Cell
- (void) layout
{
    [super layout];
    [(Source *) [(NSTableView *) [[self superview] superview] delegate] cellDidLayOut];
}

- (void) viewWillDraw
{
    willDraws++;
    [super viewWillDraw];
}

- (void) drawRect: (NSRect) rect
{
    draws++;
}
@end

@implementation Source
- (void) cellDidLayOut
{
    if (changed || !(shorten || reload))
        return;
    changed = YES;
    if (shorten) {
        height = 20;
        [table noteHeightOfRowsWithIndexesChanged: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, rows)]];
    } else {
        rows = 1;
        [table reloadData];
    }
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView
{
    return rows;
}

- (CGFloat) tableView: (NSTableView *) tableView heightOfRow: (NSInteger) row
{
    return height;
}

- (NSView *) tableView: (NSTableView *) tableView viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row
{
    if ([[column identifier] isEqual: @"nil"]) {
        nilAsks++;
        return nil;
    }
    Cell *cell = [[[Cell alloc] initWithFrame: NSZeroRect] autorelease];
    NSView *label = [[[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 10)] autorelease];

    cell->label = label;
    [label setTranslatesAutoresizingMaskIntoConstraints: NO];
    [cell addSubview: label];
    [NSLayoutConstraint activateConstraints: [NSArray arrayWithObjects:
            [[label widthAnchor] constraintEqualToConstant: 50], [[label heightAnchor] constraintEqualToConstant: 10],
            [[label leadingAnchor] constraintEqualToAnchor: [cell leadingAnchor] constant: 4],
            [[label centerYAnchor] constraintEqualToAnchor: [cell centerYAnchor]], nil]];
    [cell setNeedsLayout: YES];
    cells[row] = cell;
    return cell;
}
@end

static BOOL centred(Cell *cell)
{
    return cell != nil && NSHeight([cell frame]) >= 15 &&
           fabs(NSMidY([cell->label frame]) - NSMidY([cell bounds])) <= 1;
}

// A window of 300 by 200 points showing a table of 20 rows, 40 points high, in a scroll view
static NSWindow *makeWindow(Source **sourceOut)
{
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)] autorelease];
    Source *source = [[Source alloc] init];

    source->rows = 20;
    source->height = 40;
    source->table = table;
    [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease]];
    [table setHeaderView: nil];
    [table setDataSource: source];
    [table setDelegate: source];
    [scroll setDocumentView: table];
    [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
    [[window contentView] addSubview: scroll];
    [table reloadData];
    [window orderFront: nil];
    *sourceOut = source;
    return window;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        Source *source;
        NSWindow *window = makeWindow(&source);

        [window displayIfNeeded];
        expect(centred(source->cells[0]), "the constrained subview is centred");
        expect(source->cells[8] == nil, "rows out of view are not made");
        expect(source->cells[0] != nil && source->cells[0]->willDraws == 1, "a new row is sent -viewWillDraw once");
        NSScrollView *scroll = [source->table enclosingScrollView];
        [[scroll contentView] scrollToPoint: NSMakePoint(0, 420)];
        [scroll reflectScrolledClipView: [scroll contentView]];
        [window displayIfNeeded];
        expect(centred(source->cells[12]), "a row that a scroll brings into view is laid out");
        [[scroll contentView] scrollToPoint: NSZeroPoint];
        [scroll reflectScrolledClipView: [scroll contentView]];
        [window displayIfNeeded];
        [window setContentSize: NSMakeSize(300, 400)];
        [window displayIfNeeded];
        expect(centred(source->cells[8]), "a row that a resize brings into view is laid out");
        [window close];

        // a nil answer is asked for no more often than -drawRow:clipRect: alone asks: twice for a new row, then once
        window = makeWindow(&source);
        source->rows = 3;
        [source->table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"nil"] autorelease]];
        [source->table reloadData];
        source->nilAsks = 0;
        [window displayIfNeeded];
        expect(source->nilAsks > 0 && source->nilAsks <= 6, "a nil cell view is asked for as its row is made");
        for (int i = 0; i < 2; i++) {
            source->nilAsks = 0;
            [source->table setNeedsDisplay: YES];
            [window displayIfNeeded];
            // -viewWillDraw and -drawRow:clipRect: each ask for a missing view, as before this test
            expect(source->nilAsks <= 6, "a redraw asks at most twice a row for a nil cell view");
        }
        [window close];

        window = makeWindow(&source);
        source->shorten = YES;
        [window displayIfNeeded];
        expect(source->changed, "a cell view's -layout ran before the display ended");
        expect(source->cells[7] != nil && source->cells[7]->draws > 0 && centred(source->cells[7]),
               "the rows that fit after -layout shortened them are drawn");
        [window close];

        window = makeWindow(&source);
        source->reload = YES;
        @try {
            [window displayIfNeeded];
            expect(source->changed && [source->table numberOfRows] == 1 && source->cells[0]->draws > 0,
                   "a reload from -layout is drawn");
        } @catch (NSException *exception) {
            expect(NO, "a reload from -layout raises nothing");
        }
        [window close];
    }
    if (failures)
        printf("FAILED %d\n", failures);
    else
        puts("ALL PASSED");
    return failures ? 1 : 0;
}
