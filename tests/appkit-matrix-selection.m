// Copyright (C) 2026 Lubos Dolezel
//
// How a matrix selects cells for the program, and how the selection follows its cell
// (https://developer.apple.com/documentation/appkit/nsmatrix). Observed on macOS 26.7.3. Prints PASS.
// Build: clang -framework AppKit appkit-matrix-selection.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int failures;
static NSWindow *window;

@interface TagCell : NSButtonCell
@end

@implementation TagCell
- (NSComparisonResult) backwards: (NSCell *) other {
    return [other tag] < [self tag] ? NSOrderedAscending : NSOrderedDescending;
}
@end

static NSInteger ascending(id one, id other, void *context) {
    return [one tag] < [other tag] ? NSOrderedAscending : NSOrderedDescending;
}

static void holds(const char *step, BOOL good) {
    if (!good) {
        printf("FAIL %s\n", step);
        failures++;
    }
}

// The cells are numbered by their tags.
static NSMatrix *matrixOf(NSMatrixMode mode, NSInteger rows, NSInteger columns) {
    TagCell *cell = [[[TagCell alloc] initTextCell: @"x"] autorelease];
    [cell setButtonType: NSPushOnPushOffButton];
    NSMatrix *matrix = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 300, 200) mode: mode prototype: cell
                                           numberOfRows: rows numberOfColumns: columns] autorelease];
    for (NSUInteger i = 0; i < [[matrix cells] count]; i++)
        [[[matrix cells] objectAtIndex: i] setTag: i];
    return matrix;
}

// The states of all cells, and the tag of the selected one (-1: none)
static void expect(const char *step, NSMatrix *matrix, const char *states, NSInteger tag) {
    char found[64];
    int length = 0;

    for (NSCell *cell in [matrix cells])
        found[length++] = [cell state] ? '1' : '0';
    found[length] = 0;
    NSCell *selected = [matrix selectedCell];
    NSInteger foundTag = selected ? [selected tag] : -1;
    if (strcmp(found, states) != 0 || foundTag != tag) {
        printf("FAIL %s: %s with cell %d, not %s with cell %d\n", step, found, (int) foundTag, states, (int) tag);
        failures++;
    }
    if (selected != nil && ([matrix cellAtRow: [matrix selectedRow] column: [matrix selectedColumn]] != selected ||
                            ![[matrix selectedCells] containsObject: selected])) {
        printf("FAIL %s: row, column or selectedCells do not fit the selected cell\n", step);
        failures++;
    }
}

static void testRanges(void) {
    static const struct {
        int from, to, anchor, highlight, byRect;
        const char *states;
    } drags[] = {
        // Cells 0, 4 and 8 are on before.
        {1, 5, 1, 1, 0, "111111001"}, {1, 5, 1, 0, 0, "100000001"}, {5, 2, 1, 1, 0, "100000001"}, {5, 2, 1, 0, 0, "100111001"},
        {0, 8, 4, 1, 0, "000011111"}, {4, 4, 4, 1, 0, "100010001"}, {0, 2, -1, 1, 0, "111010001"}, {1, 5, 3, 1, 1, "000111001"},
        {2, 3, 4, 1, 1, "000110001"}, {5, 3, 1, 1, 1, "110110001"}, {0, 8, 4, 1, 1, "000011011"}, {8, 0, 4, 0, 1, "001001111"},
    };

    for (size_t i = 0; i < sizeof(drags) / sizeof(*drags); i++) {
        NSMatrix *matrix = matrixOf(NSListModeMatrix, 3, 3);
        char step[64];

        [matrix setSelectionByRect: drags[i].byRect];
        for (int k = 0; k < 9; k += 4) {
            [[[matrix cells] objectAtIndex: k] setState: NSOnState];
            [[[matrix cells] objectAtIndex: k] setHighlighted: YES];
        }
        [matrix setSelectionFrom: drags[i].from to: drags[i].to anchor: drags[i].anchor highlight: drags[i].highlight];
        snprintf(step, sizeof(step), "from %d to %d, anchor %d", drags[i].from, drags[i].to, drags[i].anchor);
        expect(step, matrix, drags[i].states, drags[i].to);
    }

    NSMatrix *matrix = matrixOf(NSRadioModeMatrix, 3, 3);
    [matrix setSelectionFrom: 1 to: 3 anchor: 1 highlight: NO];
    expect("a range in radio mode", matrix, "000100000", 3);

    BOOL raised = NO;
    @try {
        [matrixOf(NSListModeMatrix, 3, 3) setSelectionFrom: 7 to: 20 anchor: 7 highlight: YES];
    } @catch (NSException *exception) {
        raised = YES;
    }
    holds("a range beyond the cells raises", raised);
}

static void testMovedCells(NSMatrixMode mode, BOOL allowsEmpty) {
    BOOL picksFirst = mode == NSRadioModeMatrix && !allowsEmpty;
    NSMatrix *matrix = matrixOf(mode, 3, 2);

    expect("new", matrix, mode == NSRadioModeMatrix ? "100000" : "000000", mode == NSRadioModeMatrix ? 0 : -1);
    [matrix setAllowsEmptySelection: allowsEmpty];
    [matrix selectCellAtRow: 1 column: 1];
    [matrix insertRow: 0];
    [matrix insertColumn: 0];
    expect("inserted before", matrix, "000000001000", 3);
    [matrix removeRow: 0];
    [matrix removeColumn: 0];
    expect("removed before", matrix, "000100", 3);
    [matrix sortUsingSelector: @selector(backwards:)];
    expect("sorted", matrix, "001000", 3);
    [matrix sortUsingFunction: ascending context: NULL];
    expect("sorted back", matrix, "000100", 3);
    [matrix removeRow: 1];
    expect("its row removed", matrix, picksFirst ? "1000" : "0000", picksFirst ? 0 : -1);
    [matrix selectCellAtRow: 1 column: 1];
    [matrix renewRows: 2 columns: 2];
    expect("renewed", matrix, picksFirst ? "1000" : "0000", picksFirst ? 0 : -1);
}

static void testStates(void) {
    NSMatrix *radio = matrixOf(NSRadioModeMatrix, 2, 2);
    [radio setState: NSOnState atRow: 0 column: 1];
    expect("radio on", radio, "0100", 1);
    [radio setState: NSOffState atRow: 0 column: 1];
    [radio deselectSelectedCell];
    [radio selectAll: nil];
    [radio selectCellAtRow: 5 column: 1];
    holds("no such tag", ![radio selectCellWithTag: 9]);
    expect("radio stays", radio, "0100", 1);
    [radio setAllowsEmptySelection: YES];
    [radio setState: NSOffState atRow: 0 column: 1];
    expect("radio off", radio, "0000", -1);

    NSMatrix *track = matrixOf(NSTrackModeMatrix, 2, 2);
    [track selectCellAtRow: 0 column: 0];
    [track selectCellAtRow: 1 column: 1];
    expect("track mode keeps the states", track, "1001", 3);
    [track setState: NSOnState atRow: 0 column: 1];
    expect("track mode on", track, "1101", 3);
    [track selectAll: nil];
    expect("track mode all", track, "1111", 3);
    [track deselectSelectedCell];
    expect("track mode deselected", track, "1110", -1);

    NSMatrix *list = matrixOf(NSListModeMatrix, 2, 2);
    [list selectCellAtRow: 0 column: 0];
    [list selectCellAtRow: 1 column: 1];
    expect("list mode selects one", list, "0001", 3);
    holds("list mode highlights one", [[list selectedCells] count] == 1);
    [list selectAll: nil];
    expect("list mode all", list, "1111", 3);
    holds("list mode highlights all", [[list selectedCells] count] == 4);
    [list deselectSelectedCell];
    expect("list mode deselected", list, "1110", -1);
}

// Text cells that can be edited are not selected before they can be: a new matrix has no window yet.
static void testTextCells(void) {
    NSTextFieldCell *cell = [[[NSTextFieldCell alloc] initTextCell: @"x"] autorelease];
    NSMatrix *plain = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 100) mode: NSRadioModeMatrix prototype: cell
                                          numberOfRows: 3 numberOfColumns: 1] autorelease];
    holds("plain text cells", [plain selectedRow] == 0);

    [cell setEditable: YES];
    NSMatrix *matrix = [[[NSMatrix alloc] initWithFrame: NSMakeRect(0, 0, 200, 100) mode: NSRadioModeMatrix prototype: cell
                                           numberOfRows: 3 numberOfColumns: 1] autorelease];
    holds("text cells", [matrix selectedCell] == nil);
    [[window contentView] addSubview: matrix];
    [matrix setState: NSOnState atRow: 2 column: 0];
    holds("text cell on", [matrix selectedRow] == 2 && [matrix currentEditor] != nil);
    [matrix removeRow: 2];
    holds("its row removed", [matrix selectedRow] == 0 && [matrix currentEditor] != nil);
    [matrix setSelectionFrom: 0 to: 1 anchor: 0 highlight: YES];
    holds("text cells, a range", [matrix selectedRow] == 1 && [matrix currentEditor] != nil);
    [matrix renewRows: 3 columns: 1];
    holds("text cells renewed", [matrix selectedRow] == 0 && [matrix currentEditor] != nil);
    [window makeFirstResponder: nil];
    [matrix removeFromSuperview];
}

static void click(NSMatrix *matrix, NSInteger row, NSInteger column) {
    NSRect frame = [matrix cellFrameAtRow: row column: column];
    NSPoint point = [matrix convertPoint: NSMakePoint(NSMidX(frame), NSMidY(frame)) toView: nil];
    NSEventType types[] = {NSLeftMouseUp, NSLeftMouseDown};

    for (int i = 0; i < 2; i++) {
        NSEvent *event = [NSEvent mouseEventWithType: types[i] location: point modifierFlags: 0 timestamp: 1
                                        windowNumber: [window windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 1];
        if (i == 0)
            [NSApp postEvent: event atStart: NO];
        else
            [matrix mouseDown: event];
    }
}

static void testClicks(NSMatrixMode mode) {
    NSMatrix *matrix = matrixOf(mode, 2, 2);

    [matrix setCellSize: NSMakeSize(60, 20)];
    [[window contentView] addSubview: matrix];
    [[matrix cellAtRow: 1 column: 0] setState: NSOnState];
    [[matrix cellAtRow: 1 column: 1] setState: NSOnState];
    click(matrix, 0, 1);
    expect("clicked on", matrix, "0111", 1);
    click(matrix, 0, 1);
    expect("clicked off", matrix, "0011", 1);
    click(matrix, 1, 0);
    expect("clicked another", matrix, "0001", 2);
    [matrix removeFromSuperview];
}

// The mouse goes down on the first of these cells of a column, over the others, and up on the last one.
static void dragOver(NSMatrix *matrix, const char *rows) {
    NSEvent *down = nil;
    size_t count = strlen(rows);

    for (size_t i = 0; i <= count; i++) {
        NSRect frame = [matrix cellFrameAtRow: rows[MIN(i, count - 1)] - '0' column: 0];
        NSEvent *event = [NSEvent mouseEventWithType: i == 0 ? NSLeftMouseDown : i < count ? NSLeftMouseDragged : NSLeftMouseUp
                                            location: [matrix convertPoint: NSMakePoint(NSMidX(frame), NSMidY(frame)) toView: nil]
                                       modifierFlags: 0 timestamp: [[NSProcessInfo processInfo] systemUptime]
                                        windowNumber: [window windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: i < count];
        if (i == 0)
            down = event;
        else
            [NSApp postEvent: event atStart: NO];
    }
    [matrix mouseDown: down];
}

static void testDrags(void) {
    NSMatrix *matrix = matrixOf(NSListModeMatrix, 5, 1);

    [matrix setCellSize: NSMakeSize(60, 20)];
    [[window contentView] addSubview: matrix];
    dragOver(matrix, "010");
    expect("dragged there and back", matrix, "10000", 0);
    holds("only that cell is selected", [[matrix selectedCells] count] == 1);
    dragOver(matrix, "0121");
    expect("dragged back by one", matrix, "11000", 1);
    holds("two cells are selected", [[matrix selectedCells] count] == 2);
    dragOver(matrix, "3210");
    expect("dragged up", matrix, "11110", 0);
    [matrix removeFromSuperview];
}

static void testAbort(void) {
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 22)] autorelease];

    [[window contentView] addSubview: field];
    [field setStringValue: @"old"];
    holds("nothing to abort", ![field abortEditing]);
    [window makeFirstResponder: field];
    [(NSTextView *) [field currentEditor] insertText: @"new" replacementRange: NSMakeRange(NSNotFound, 0)];
    // The text is not checked: Darling keeps what was typed.
    holds("aborted", [field abortEditing] && [field currentEditor] == nil);
    holds("aborted once", ![field abortEditing]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300) styleMask: NSTitledWindowMask
                                               backing: NSBackingStoreBuffered defer: NO];
        testRanges();
        for (int mode = 0; mode < 4; mode++) {
            testMovedCells(mode, NO);
            testMovedCells(mode, YES);
        }
        testStates();
        testTextCells();
        testClicks(NSHighlightModeMatrix);
        testClicks(NSTrackModeMatrix);
        testDrags();
        testAbort();
        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
