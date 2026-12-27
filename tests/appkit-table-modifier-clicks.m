// Copyright (C) 2026 Lubos Dolezel
//
// Which rows of an NSTableView clicks with the Command, Shift and Option keys select. The numbers were observed on macOS 26.7.3
// with clicks delivered by -[NSWindow sendEvent:]. The table delegate protocols declare the notification messages, as Apple
// documents them; this file does not compile if they do not.
// Build: clang -framework AppKit appkit-table-modifier-clicks.m (no ARC)
#pragma clang diagnostic error "-Wobjc-method-access"
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <string.h>

static int failures;
static NSTableView *table;
static NSWindow *window;

void sendTableNote(id<NSTableViewDelegate> delegate, NSNotification *note) { [delegate tableViewSelectionDidChange: note]; }
void sendOutlineNote(id<NSOutlineViewDelegate> delegate, NSNotification *note) { [delegate outlineViewSelectionDidChange: note]; }

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    int changes;
    NSInteger refused, rows;
}
@end

@implementation Source
- (NSInteger) numberOfRowsInTableView: (NSTableView *) t { return rows; }
- (id) tableView: (NSTableView *) t objectValueForTableColumn: (NSTableColumn *) c row: (NSInteger) row { return @"x"; }
- (BOOL) tableView: (NSTableView *) t shouldSelectRow: (NSInteger) row { return row != refused; }
- (void) tableViewSelectionDidChange: (NSNotification *) note { changes++; }
@end

static Source *source;

static void click(NSInteger row, NSUInteger flags) {
    static NSInteger serial = 1;
    static NSTimeInterval time = 0;
    NSPoint p = [table convertPoint: NSMakePoint(20, NSMidY([table rectOfRow: row])) toView: nil];
    time = MAX(time + 5, [[NSProcessInfo processInfo] systemUptime]);
    // The mouse-up goes in first so that a tracking loop in mouseDown finds it.
    [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseUp location: p modifierFlags: flags timestamp: time + 0.05
                                     windowNumber: [window windowNumber] context: nil eventNumber: serial clickCount: 1 pressure: 0]
             atStart: NO];
    [window sendEvent: [NSEvent mouseEventWithType: NSLeftMouseDown location: p modifierFlags: flags timestamp: time
                                      windowNumber: [window windowNumber] context: nil eventNumber: serial clickCount: 1 pressure: 1]];
    serial++;
    NSEvent *event;
    while ((event = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                          inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
        [NSApp sendEvent: event];
}

static void drag(NSInteger from, NSInteger to) {
    static NSInteger serial = 1000;
    static NSTimeInterval offset = 100000;
    NSTimeInterval time = [[NSProcessInfo processInfo] systemUptime] + (offset += 5);
    NSPoint down = [table convertPoint: NSMakePoint(20, NSMidY([table rectOfRow: from])) toView: nil], up = down;
    for (NSInteger row = from; row != to;) {
        row += to > from ? 1 : -1;
        up = [table convertPoint: NSMakePoint(20, NSMidY([table rectOfRow: row])) toView: nil];
        [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseDragged location: up modifierFlags: 0 timestamp: time + 0.1
                                         windowNumber: [window windowNumber] context: nil eventNumber: serial clickCount: 1 pressure: 1]
                 atStart: NO];
    }
    [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseUp location: up modifierFlags: 0 timestamp: time + 0.2
                                     windowNumber: [window windowNumber] context: nil eventNumber: serial clickCount: 1 pressure: 0]
             atStart: NO];
    [window sendEvent: [NSEvent mouseEventWithType: NSLeftMouseDown location: down modifierFlags: 0 timestamp: time
                                      windowNumber: [window windowNumber] context: nil eventNumber: serial clickCount: 1 pressure: 1]];
    serial++;
}

// steps: "c3=13" is a click with Command on row 3, after which rows 1 and 3 are selected; s is Shift, o Option, d14 a drag from row 1
// to row 4, p25 a program that selects rows 2 and 5, and n5 a table that now has 5 rows. Only the rows are compared: on macOS
// -selectedRow is mostly the row clicked last, and here it is the first one.
static void run(BOOL multiple, BOOL empty, const char *steps, int changes) {
    [table setAllowsMultipleSelection: multiple];
    [table setAllowsEmptySelection: YES];
    [table deselectAll: nil];
    [table setAllowsEmptySelection: empty];
    source->changes = 0;
    for (NSString *step in [[NSString stringWithUTF8String: steps] componentsSeparatedByString: @" "]) {
        NSArray *sides = [step componentsSeparatedByString: @"="];
        NSString *keys = [sides objectAtIndex: 0];
        NSInteger row = [[keys substringFromIndex: [keys length] - 1] integerValue];
        NSUInteger flags = 0;
        if ([keys rangeOfString: @"c"].length) flags |= NSCommandKeyMask;
        if ([keys rangeOfString: @"s"].length) flags |= NSShiftKeyMask;
        if ([keys rangeOfString: @"o"].length) flags |= NSAlternateKeyMask;
        NSInteger other = [keys length] > 2 ? [[keys substringWithRange: NSMakeRange(1, 1)] integerValue] : row;
        if ([keys hasPrefix: @"p"]) {
            NSMutableIndexSet *set = [NSMutableIndexSet indexSetWithIndex: row];
            [set addIndex: other];
            [table selectRowIndexes: set byExtendingSelection: NO];
        } else if ([keys hasPrefix: @"n"]) {
            source->rows = row;
            [table noteNumberOfRowsChanged];
        } else if ([keys hasPrefix: @"d"])
            drag(other, row);
        else
            click(row, flags);
        NSMutableString *rows = [NSMutableString string];
        for (NSInteger i = 0; i < 8; i++)
            if ([table isRowSelected: i])
                [rows appendFormat: @"%d", (int) i];
        if (![rows isEqual: [sides objectAtIndex: 1]]) {
            printf("FAIL multiple %d empty %d \"%s\" at %s: rows {%s}\n", multiple, empty, steps, [step UTF8String], [rows UTF8String]);
            failures++;
            return;
        }
    }
    if (changes >= 0 && source->changes != changes) {
        printf("FAIL multiple %d empty %d \"%s\": %d changes, not %d\n", multiple, empty, steps, source->changes, changes);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSBorderlessWindowMask
                                               backing: NSBackingStoreBuffered defer: NO];
        table = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease];
        [column setWidth: 250];
        [column setEditable: NO];
        [table addTableColumn: column];
        source = [[Source alloc] init];
        source->refused = -1;
        source->rows = 8;
        [table setDataSource: source];
        [table setDelegate: source];
        [[window contentView] addSubview: table];
        [window orderFront: nil];
        [table reloadData];
        click(0, 0); // the first click may only bring the window to the front

        for (int empty = 0; empty < 2; empty++) {
            run(YES, empty, "1=1 o3=3 o3=3 o5=5", 3);
            run(YES, empty, "3=3 s5=345 s1=123 s2=23 s6=3456 1=1", 6);
            run(YES, empty, "s4=01234 s6=0123456", 2);
            run(YES, empty, "1=1 c3=13 s5=1345 s4=134 cs7=1347 c4=137 s6=1367", 7);
            run(YES, empty, "5=5 s3=345 s1=12345 s7=567", 4);
            run(YES, empty, "1=1 c4=14 c6=146 c4=16 s2=123456", 5);
            run(NO, empty, "1=1 c3=3 s5=5 s4=4 cs7=7 c4=4 s6=6", 7);
            run(NO, empty, "1=1 o3=3 o3=3 o5=5", 3);
        }
        run(YES, YES, "c2=2 c2= c4=4", 3);
        run(YES, NO, "c2=2 c2=2 c4=24", 2);
        run(NO, YES, "c2=2 c2= c4=4", 3);
        run(NO, NO, "c2=2 c2=2 c4=4", 2);
        // Command takes a row out, then Shift.
        run(YES, YES, "1=1 c6=16 c3=136 c1=36 s4=346", 5);
        run(YES, YES, "6=6 c1=16 c3=136 c3=16 s4=1456", 5);
        run(YES, YES, "5=5 c2=25 c7=257 c2=57 s4=457", 5);
        run(YES, YES, "4=4 c6=46 c1=146 c4=16 s3=13456", 5);
        run(YES, YES, "1=1 c5=15 s3=1345 c3=145 s0=01234", 5);
        // The program selects rows between the clicks.
        run(YES, YES, "1=1 p4=4 s6=456 s2=234", -1);
        run(YES, YES, "1=1 p25=25 s7=2567", -1);
        run(YES, YES, "1=1 p25=25 s3=2345", -1);
        // A drag selects rows like a Shift-click.
        run(YES, YES, "d14=1234 s6=123456 s2=12", -1);
        run(YES, YES, "d41=1234 s6=456 s2=234", -1);
        run(YES, YES, "1=1 c4=14 d56=56 s7=567", -1);
        // The delegate refuses a row in the middle.
        source->refused = 3;
        run(YES, YES, "1=1 s5=1245 s4=124 c3=124", -1);
        run(YES, YES, "1=1 3=1 s5=1245", -1);
        run(YES, YES, "1=1 c5=15 3=15 s6=156", -1);
        run(YES, YES, "1=1 s3=12 s5=1245", -1);
        // The refused row is gone before the next click.
        source->refused = 7;
        run(YES, YES, "1=1 7=1 n5=1 s3=123", -1);
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
