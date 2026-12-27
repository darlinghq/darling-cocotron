// Copyright (C) 2026 Lubos Dolezel
//
// Which selected row -[NSTableView selectedRow] gives. Apple documents "the last selected row"
// (https://developer.apple.com/documentation/appkit/nstableview/selectedrow). The sequences below, with clicks, keys and
// selections by the program, were observed on macOS 26.7.3.
// Build: clang -framework AppKit appkit-table-selected-row.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static NSInteger rowCount = 8;
static NSTableView *table;
static NSWindow *window;

@interface Source : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    NSInteger refused, notified;
}
@end

@implementation Source
- (NSInteger) numberOfRowsInTableView: (NSTableView *) t { return rowCount; }
- (id) tableView: (NSTableView *) t objectValueForTableColumn: (NSTableColumn *) c row: (NSInteger) row { return [NSString stringWithFormat: @"%c", (int) ('a' + row)]; }
- (BOOL) tableView: (NSTableView *) t shouldSelectRow: (NSInteger) row { return row != refused; }
- (void) tableViewSelectionDidChange: (NSNotification *) note { notified = [table selectedRow]; }
@end

@interface Tree : NSObject <NSOutlineViewDataSource, NSOutlineViewDelegate>
@end
@implementation Tree
- (NSInteger) outlineView: (NSOutlineView *) v numberOfChildrenOfItem: (id) item { return item == nil ? 4 : [item length] == 1 ? 2 : 0; }
- (id) outlineView: (NSOutlineView *) v child: (NSInteger) i ofItem: (id) item {
    static NSArray *top, *sub;
    if (top == nil) {
        top = [[NSArray alloc] initWithObjects: @"A", @"B", @"C", @"D", nil];
        sub = [[NSArray alloc] initWithObjects: @"A1", @"A2", @"B1", @"B2", @"C1", @"C2", @"D1", @"D2", nil];
    }
    return item == nil ? [top objectAtIndex: i] : [sub objectAtIndex: [top indexOfObject: item] * 2 + i];
}
- (BOOL) outlineView: (NSOutlineView *) v isItemExpandable: (id) item { return [item length] == 1; }
- (id) outlineView: (NSOutlineView *) v objectValueForTableColumn: (NSTableColumn *) c byItem: (id) item { return item; }
@end

static Source *source;

static void click(NSInteger row, NSUInteger flags) {
    static NSInteger serial = 1;
    static NSTimeInterval time = 0;
    NSPoint p = [table convertPoint: NSMakePoint([table isKindOfClass: [NSOutlineView class]] ? 100 : 20, NSMidY([table rectOfRow: row])) toView: nil];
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

static void key(unichar character, unsigned short code, NSUInteger flags) {
    NSString *text = [NSString stringWithCharacters: &character length: 1];
    [table keyDown: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: flags | (character >= 0xF700 ? NSNumericPadKeyMask | NSFunctionKeyMask : 0)
                                    timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [window windowNumber] context: nil
                                   characters: text charactersIgnoringModifiers: text isARepeat: NO keyCode: code]];
}

// Each step is what happens, the rows selected then, and -selectedRow: a number is a click on that row, c with Command, s with
// Shift, d14 a drag from row 1 to 4; u and v are the arrow keys up and down, U and V with Shift; the program selects (p), adds (e) or
// deselects (x) rows, selects all (a) or none (z), or reloads the table (r); t3 types the text of row 3, and n5 leaves the table with
// 5 rows. As on macOS, where a Shift-click starts is kept from one sequence to the next.
static void run(BOOL multiple, NSInteger refused, const char *steps) {
    rowCount = 8;
    [table noteNumberOfRowsChanged];
    source->refused = -1;
    [table setAllowsMultipleSelection: multiple];
    [table deselectAll: nil];
    source->refused = refused;
    source->notified = -1;
    for (NSString *step in [[NSString stringWithUTF8String: steps] componentsSeparatedByString: @" "]) {
        NSArray *sides = [step componentsSeparatedByString: @"="];
        NSString *what = [sides objectAtIndex: 0];
        NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < [what length]; i++)
            if ([what characterAtIndex: i] >= '0' && [what characterAtIndex: i] <= '9')
                [set addIndex: [what characterAtIndex: i] - '0'];
        NSInteger last = [what characterAtIndex: [what length] - 1] - '0';
        switch ([what characterAtIndex: 0]) {
        case 'p': [table selectRowIndexes: set byExtendingSelection: NO]; break;
        case 'e': [table selectRowIndexes: set byExtendingSelection: YES]; break;
        case 'x': [table deselectRow: last]; break;
        case 'a': [table selectAll: nil]; break;
        case 'n': rowCount = last; [table noteNumberOfRowsChanged]; break;
        case 't': key('a' + last, 0, 0); break;
        case 'z': [table deselectAll: nil]; break;
        case 'r': [table reloadData]; break;
        case 'u': key(NSUpArrowFunctionKey, 126, 0); break;
        case 'v': key(NSDownArrowFunctionKey, 125, 0); break;
        case 'U': key(NSUpArrowFunctionKey, 126, NSShiftKeyMask); break;
        case 'V': key(NSDownArrowFunctionKey, 125, NSShiftKeyMask); break;
        case 'c': click(last, NSCommandKeyMask); break;
        case 's': click(last, NSShiftKeyMask); break;
        case 'd': drag([what characterAtIndex: 1] - '0', last); break;
        default: click(last, 0);
        }
        NSMutableString *result = [NSMutableString string];
        for (NSInteger i = 0; i < 8; i++)
            if ([table isRowSelected: i])
                [result appendFormat: @"%d", (int) i];
        [result appendFormat: @"/%d", (int) [table selectedRow]];
        if (![result isEqual: [sides objectAtIndex: 1]]) {
            printf("FAIL multiple %d refused %d \"%s\" at %s: %s\n", multiple, (int) refused, steps, [step UTF8String], [result UTF8String]);
            failures++;
            return;
        }
    }
}

// Steps: +A expands item A, -A collapses it, the program selects it alone (!A) or in addition (=A), and
// @A is a click on it, &A with Command, ^A with Shift; then the selected items and the last one.
static void runOutline(NSOutlineView *outlineView, const char *steps) {
    NSArray *items = [@"A B C D A1 A2 B1 B2 C1 C2 D1 D2" componentsSeparatedByString: @" "];
    [outlineView collapseItem: nil collapseChildren: YES];
    [outlineView deselectAll: nil];
    for (NSString *step in [[NSString stringWithUTF8String: steps] componentsSeparatedByString: @" "]) {
        NSArray *sides = [[step substringFromIndex: 1] componentsSeparatedByString: @":"];
        id item = [items objectAtIndex: [items indexOfObject: [sides objectAtIndex: 0]]];
        unichar what = [step characterAtIndex: 0];
        if (what == '+')
            [outlineView expandItem: item];
        else if (what == '-')
            [outlineView collapseItem: item];
        else if (what == '@' || what == '&' || what == '^')
            click([outlineView rowForItem: item], what == '&' ? NSCommandKeyMask : what == '^' ? NSShiftKeyMask : 0);
        else
            [outlineView selectRowIndexes: [NSIndexSet indexSetWithIndex: [outlineView rowForItem: item]] byExtendingSelection: what == '='];
        NSMutableString *result = [NSMutableString string];
        for (NSInteger i = 0; i < [outlineView numberOfRows]; i++)
            if ([outlineView isRowSelected: i])
                [result appendString: [outlineView itemAtRow: i]];
        [result appendFormat: @"/%@", [outlineView selectedRow] < 0 ? @"" : [outlineView itemAtRow: [outlineView selectedRow]]];
        if (![result isEqual: [sides objectAtIndex: 1]]) {
            printf("FAIL \"%s\" at %s: %s\n", steps, [step UTF8String], [result UTF8String]);
            failures++;
            return;
        }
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
        [table setDataSource: source];
        [table setDelegate: source];
        [[window contentView] addSubview: table];
        [window orderFront: nil];
        [table reloadData];
        click(0, 0); // the first click may only bring the window to the front

        run(YES, -1, "p5=5/5 p15=15/5 p1=1/1 p15=15/1 p135=135/1");
        run(YES, -1, "p5=5/5 e1=15/1 e3=135/3 x3=15/1 x5=1/1");
        run(YES, -1, "p1=1/1 e35=135/5 e2=1235/2 x2=135/1");
        run(YES, -1, "p35=35/5 e35=35/5 e5=35/5 e3=35/3");
        run(YES, -1, "p26=26/6 x6=2/2 e4=24/4 x4=2/2");
        run(YES, -1, "1=1/1 c4=14/4 e2=124/2 x2=14/1");
        run(YES, -1, "1=1/1 c5=15/5 e3=135/3 x1=35/3");
        run(YES, -1, "a=01234567/7");
        run(YES, -1, "3=3/3 a=01234567/7");
        run(YES, -1, "p3=3/3 a=01234567/7 z=/-1");
        run(YES, -1, "p25=25/5 r=25/5");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 r=135/3");
        run(YES, -1, "3=3/3 u=2/2 u=1/1 v=2/2");
        run(YES, -1, "3=3/3 U=23/2 U=123/1 V=23/2 V=3/3 V=34/4");
        run(YES, -1, "3=3/3 V=34/4 V=345/5 U=34/4 U=3/3 U=23/2");
        run(YES, -1, "p25=25/5 u=4/4");
        run(YES, -1, "p25=25/5 v=6/6");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 u=2/2");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 v=4/4");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 U=1235/1");
        run(YES, -1, "p25=25/5 U=245/4 s0=012345/0");
        run(YES, -1, "3=3/3 V=34/4 V=345/5 s1=123/1");
        run(YES, -1, "3=3/3 U=23/2 s6=3456/6");
        run(YES, -1, "p246=246/6 x4=26/6");
        run(YES, -1, "p246=246/6 x6=24/4 x4=2/2");
        run(YES, -1, "1=1/1 c6=16/6 c5=156/5 c6=15/5 s3=1345/3");
        run(YES, -1, "1=1/1 c3=13/3 c5=135/5 c5=13/3 s0=0123/0");
        run(YES, -1, "2=2/2 c4=24/4 c5=245/5 c5=24/4 s7=24567/7");
        run(NO, -1, "p5=5/5 p1=1/1 e3=13/3");
        run(NO, -1, "3=3/3 U=2/2 V=3/3");
        run(NO, -1, "3=3/3 u=2/2 v=3/3");
        run(NO, -1, "p5=5/5 x5=/-1");
        run(YES, -1, "1=1/1 c6=16/6 c3=136/3 c1=36/3 s4=346/4");
        run(YES, -1, "6=6/6 c1=16/1 c3=136/3 c3=16/6 s4=1456/4");
        run(YES, -1, "1=1/1 c6=16/6 c3=136/3 c3=16/6 s4=1456/4");
        run(YES, -1, "5=5/5 c2=25/2 c7=257/7 c2=57/7 s4=457/4");
        run(YES, -1, "4=4/4 c6=46/6 c1=146/1 c4=16/1 s3=13456/3");
        run(YES, -1, "1=1/1 p4=4/4 s6=456/6 s2=234/2");
        run(YES, -1, "1=1/1 p25=25/5 s7=2567/7");
        run(YES, -1, "1=1/1 p25=25/5 s3=2345/3");
        run(YES, -1, "1=1/1 p25=25/5 s0=012345/0");
        run(YES, -1, "5=5/5 p25=25/5 s7=2567/7");
        run(YES, -1, "d14=1234/4 s6=123456/6 s2=12/2");
        run(YES, -1, "d41=1234/1 s6=456/6 s2=234/2");
        run(YES, -1, "d14=1234/4 s3=123/3");
        run(YES, -1, "1=1/1 c4=14/4 d56=56/6 s7=567/7");
        run(YES, -1, "3=3/3 s5=345/5 p3=3/3 s1=123/1");
        run(YES, -1, "1=1/1 c5=15/5 s3=1345/3 s7=1567/7");
        run(YES, -1, "1=1/1 c5=15/5 s3=1345/3 c3=145/5 s0=01234/0");
        run(YES, 3, "1=1/1 3=1/1 s5=1245/5");
        run(YES, 3, "1=1/1 c5=15/5 3=15/5 s6=156/6");
        run(YES, 3, "1=1/1 s5=1245/5 s4=124/4");
        run(YES, 3, "1=1/1 c3=1/1 s5=1245/5");
        run(YES, 3, "1=1/1 s3=12/1 s5=1245/5");
        run(YES, 3, "1=1/1 s3=12/1");
        run(YES, -1, "2=2/2 c5=25/5 p1=1/1 p25=25/5 s7=2567/7");
        run(YES, -1, "5=5/5 c2=25/2 p1=1/1 p25=25/5 s7=234567/7");
        run(YES, -1, "5=5/5 c2=25/2 p1=1/1 p25=25/5 V=256/6");
        run(YES, -1, "5=5/5 c2=25/2 e7=257/7 x7=25/5 s0=0125/0");
        run(YES, -1, "3=3/3 v=4/4 s6=456/6");
        run(YES, -1, "3=3/3 u=2/2 s6=23456/6");
        run(YES, -1, "1=1/1 c5=15/5 v=6/6 s2=23456/2");
        run(YES, -1, "1=1/1 c5=15/5 v=6/6 V=67/7 s2=234567/2");
        run(YES, -1, "3=3/3 t6=6/6 s4=456/4");
        run(YES, -1, "3=3/3 V=34/4 V=345/5 v=6/6 s2=23456/2");
        run(YES, -1, "p246=246/6 x2=46/6");
        run(YES, -1, "1=1/1 c4=14/4 c6=146/6 e2=1246/2 x2=146/1");
        run(YES, -1, "p246=246/6 e4=246/4 x4=26/2 x2=6/6");
        run(YES, -1, "1=1/1 c3=13/3 e1=13/1 s5=1345/5");
        run(YES, -1, "1=1/1 c3=13/3 e1=13/1 V=123/3");
        run(YES, -1, "1=1/1 c3=13/3 e1=13/1 U=013/0");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 V=1345/5");
        run(YES, -1, "1=1/1 c6=16/6 c5=156/5 c3=1356/3 V=13456/6");
        run(YES, -1, "1=1/1 c6=16/6 c5=156/5 c3=1356/3 V=13456/6 V=134567/7 U=13456/6");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 U=1235/1 V=235/2");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 U=1235/1 U=01235/0");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 s2=1235/2 s4=345/4");
        run(YES, -1, "p7=7/7 V=7/7");
        run(YES, -1, "p0=0/0 U=0/0");
        run(YES, -1, "7=7/7 U=67/6 V=7/7 V=7/7");
        run(YES, -1, "0=0/0 V=01/1 U=0/0 U=0/0");
        run(YES, -1, "V=0/0");
        run(YES, -1, "U=7/7");
        run(YES, -1, "v=0/0");
        run(YES, -1, "z=/-1 u=7/7");
        run(YES, -1, "1=1/1 r=1/1 s4=1234/4");
        run(YES, -1, "1=1/1 c5=15/5 r=15/5 s7=1567/7");
        run(YES, 3, "2=2/2 V=24/4");
        run(YES, 3, "2=2/2 V=24/4 V=245/5");
        run(YES, 3, "2=2/2 s4=24/4 V=245/5");
        run(YES, 3, "4=4/4 U=24/2");
        run(YES, 3, "4=4/4 U=24/2 U=124/1");
        run(YES, 3, "2=2/2 s1=12/1 V=2/2 V=24/4 V=245/5 V=2456/6");
        run(YES, -1, "5=5/5 c2=25/2 e7=257/7 s0=01257/0");
        run(YES, -1, "5=5/5 c2=25/2 e7=257/7 V=257/7");
        run(YES, -1, "4=4/4 c1=14/1 e6=146/6 s7=1234567/7");
        run(YES, -1, "3=3/3 s5=345/5 e7=3457/7 s1=1237/1");
        run(YES, -1, "3=3/3 s5=345/5 e0=0345/0 s1=0123/1");
        run(YES, -1, "2=2/2 c4=24/4 p2467=2467/4 s6=2456/6");
        run(YES, -1, "p135=135/5 e1=135/1 x1=35/3");
        run(YES, -1, "p2467=2467/7 e4=2467/4 x4=267/2");
        run(YES, -1, "p357=357/7 e3=357/3 x3=57/5");
        run(YES, -1, "1=1/1 c5=15/5 c3=135/3 s4=1345/4 s2=123/2");
        run(YES, -1, "1=1/1 c2=12/2 c5=125/5 c4=1245/4 s6=12456/6 s3=1234/3");
        run(YES, -1, "2=2/2 c6=26/6 c4=246/4 s5=2456/5 V=2456/6 U=245/5 U=24/4 U=234/2");
        run(YES, -1, "1=1/1 V=12/2 c5=125/5 V=1256/6 s3=12345/3");
        run(YES, -1, "1=1/1 c6=16/6 c4=146/4 U=1346/3 s7=14567/7");
        run(YES, -1, "4=4/4 V=45/5 V=456/6 s2=234/2 U=1234/1 V=234/2 V=34/3 V=4/4");
        run(YES, -1, "6=6/6 c1=16/1 c3=136/3 U=1236/1 U=01236/0 V=1236/1 s5=3456/5");
        run(YES, -1, "2=2/2 c3=23/3 c5=235/5 c3=25/5 V=256/6 s0=012345/0");
        run(YES, -1, "p13=13/3 V=134/4 V=1345/5 V=13456/6 s0=012345/0");
        run(YES, -1, "0=0/0 c2=02/2 c4=024/4 c2=04/4 U=034/3 s6=0456/6");
        run(YES, -1, "7=7/7 c5=57/5 c5=7/7 U=67/6 s7=7/7");
        run(YES, -1, "t3=3/3 V=34/4 s1=1234/1");
        run(YES, -1, "5=5/5 a=01234567/7 s2=2345/2");
        run(YES, -1, "5=5/5 a=01234567/7 V=01234567/7");
        run(YES, -1, "5=5/5 a=01234567/7 U=0123456/6");
        run(YES, -1, "3=3/3 c5=35/5 a=01234567/7 s4=45/4");
        run(YES, -1, "d25=2345/5 V=23456/6 s0=012/0");
        run(YES, -1, "d52=2345/2 U=12345/1 V=2345/2 V=345/3 s7=567/7");
        run(YES, -1, "d25=2345/5 U=234/4 U=23/3 U=2/2 U=12/1");
        run(YES, 3, "1=1/1 V=12/2 V=124/4 c6=1246/6 U=12456/4 U=12456/2 U=12456/1 s7=67/7");
        run(YES, 3, "5=5/5 c1=15/1 V=125/2 V=1245/5 s4=124/4");
        run(YES, 3, "d15=1245/5 V=12456/6 U=1245/5 U=124/4 U=12/2");
        run(YES, 3, "p3=3/3 V=4/4 s1=124/1");
        run(YES, 3, "p3=3/3 u=2/2");
        run(YES, 3, "0=0/0 a=0124567/7 U=012456/6");
        run(YES, 3, "4=4/4 s2=24/2 V=4/4 V=45/5");
        run(NO, -1, "5=5/5 U=4/4 s2=2/2 V=3/3");
        run(NO, 3, "4=4/4 U=2/2 s1=1/1 V=2/2 V=4/4");
        run(YES, 3, "4=4/4 c1=14/1 s3=124/1 s2=12/2");
        run(YES, 3, "4=4/4 c1=14/1 s3=124/1 s6=12456/6");
        run(YES, 3, "4=4/4 c2=24/2 s3=24/2 s1=12/1");
        run(YES, 3, "4=4/4 c1=14/1 s3=124/1 U=0124/0");
        run(YES, 3, "4=4/4 s3=4/4 s1=124/1");
        run(YES, 3, "4=4/4 c5=45/5 c1=145/1 s3=1245/1 s0=01/0");
        run(YES, -1, "1=1/1 c3=13/3 c6=136/6 n5=13/1");
        run(YES, -1, "1=1/1 c4=14/4 c3=134/3 c6=1346/6 n5=134/1");
        run(YES, -1, "2=2/2 c1=12/1 c4=124/4 c6=1246/6 n5=124/1");
        rowCount = 8;
        [table noteNumberOfRowsChanged];

        // The delegate already sees the new row when it hears of the change.
        source->refused = -1;
        [table deselectAll: nil];
        click(5, 0);
        click(2, NSCommandKeyMask);
        if (source->notified != 2) {
            printf("FAIL the delegate saw row %d\n", (int) source->notified);
            failures++;
        }

        NSOutlineView *outlineView = [[NSOutlineView alloc] initWithFrame: NSMakeRect(0, 0, 200, 300)];
        NSTableColumn *outlineColumn = [[[NSTableColumn alloc] initWithIdentifier: @"o"] autorelease];
        [outlineView addTableColumn: outlineColumn];
        [outlineView setOutlineTableColumn: outlineColumn];
        [outlineView setAllowsMultipleSelection: YES];
        [outlineView setDataSource: [[Tree alloc] init]];
        [outlineColumn setWidth: 180];
        [outlineColumn setEditable: NO];
        [[window contentView] addSubview: outlineView];
        [outlineView reloadData];
        runOutline(outlineView, "!D:D/D =C:CD/C +A:CD/C -A:CD/C");
        runOutline(outlineView, "!D:D/D =B:BD/B +A:BD/B +C:BD/B -A:BD/B -C:BD/B");
        runOutline(outlineView, "+A:/ +B:/ !D:D/D =B1:B1D/B1 =A1:A1B1D/A1 -A:B1D/B1");
        runOutline(outlineView, "+A:/ +B:/ !B2:B2/B2 =D:B2D/D =A1:A1B2D/A1 -A:B2D/B2");
        runOutline(outlineView, "+A:/ +B:/ !A1:A1/A1 =B1:A1B1/B1 -B:A1/A1");
        runOutline(outlineView, "+A:/ +B:/ !A1:A1/A1 =A2:A1A2/A2 =B2:A1A2B2/B2 -A:B2/B2");
        runOutline(outlineView, "+A:/ +B:/ +C:/ !D:D/D =B1:B1D/B1 =C:B1CD/C -B:CD/C +B:CD/C");
        runOutline(outlineView, "+A:/ !C:C/C =A1:A1C/A1 -A:C/C +A:C/C");
        runOutline(outlineView, "+A:/ +B:/ +C:/ !A:A/A =D:AD/D =B1:AB1D/B1 -B:AD/A");
        runOutline(outlineView, "+A:/ +B:/ +C:/ !C1:C1/C1 =D:C1D/D =B1:B1C1D/B1 -B:C1D/C1");
        runOutline(outlineView, "+A:/ +B:/ !A:A/A =B:AB/B =D:ABD/D =B1:ABB1D/B1 -B:ABD/A");
        runOutline(outlineView, "+A:/ +B:/ !B2:B2/B2 =D:B2D/D =B1:B1B2D/B1 -B:D/D");
        runOutline(outlineView, "+A:/ +B:/ !A1:A1/A1 =D:A1D/D =A2:A1A2D/A2 -A:D/D");
        runOutline(outlineView, "+B:/ !A:A/A =C:AC/C =D:ACD/D =B2:AB2CD/B2 -B:ACD/A");
        [table removeFromSuperview];
        table = outlineView; // for click()
        [window makeFirstResponder: outlineView];
        click(0, 0);
        runOutline(outlineView, "@B:B/B &D:BD/D +A:BD/D ^A:AA1A2BD/A");
        runOutline(outlineView, "@B:B/B &D:BD/D +A:BD/D ^C:BCD/C");
        runOutline(outlineView, "@B:B/B &D:BD/D +B:BD/D ^A:ABB1B2CD/A");
        runOutline(outlineView, "@B:B/B +A:B/B ^D:BCD/D");
        runOutline(outlineView, "@B:B/B +A:B/B ^A:AA1A2B/A");
        runOutline(outlineView, "@C:C/C &B:BC/B +A:BC/B ^D:CD/D");
        runOutline(outlineView, "+A:/ @C:C/C &B:BC/B -A:BC/B ^D:CD/D");
        runOutline(outlineView, "+A:/ @B:B/B &D:BD/D -A:BD/D ^A:ABCD/A");
        runOutline(outlineView, "+A:/ @A1:A1/A1 &D:A1D/D -A:D/D ^C:CD/C");
        runOutline(outlineView, "+A:/ @A2:A2/A2 &C:A2C/C &A1:A1A2C/A1 -A:C/C ^B:BC/B");
        runOutline(outlineView, "@B:B/B ^C:BC/C +A:BC/C ^A:AA1A2BC/A");
        runOutline(outlineView, "@B:B/B ^C:BC/C +A:BC/C ^D:CD/D");
        runOutline(outlineView, "+A:/ @B:B/B ^C:BC/C -A:BC/C ^D:CD/D");
        runOutline(outlineView, "+A:/ @B:B/B ^C:BC/C -A:BC/C ^A:ABC/A");
        runOutline(outlineView, "@A:A/A &C:AC/C +B:AC/C ^D:ACD/D");
        runOutline(outlineView, "@D:D/D &B:BD/B +C:BD/B ^A:ABD/A");
        runOutline(outlineView, "+A:/ +B:/ @D:D/D &B1:B1D/B1 -B:D/D ^A:AA1A2BCD/A");
        runOutline(outlineView, "+A:/ @B:B/B &D:BD/D +C:BD/D ^A:AA1A2BCC1C2D/A");
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
