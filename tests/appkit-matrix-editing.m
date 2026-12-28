// Copyright (C) 2026 Lubos Dolezel
//
// Editing the cells of a matrix: which cell is edited after it gets the focus, a selection by the program, Tab and clicks, and
// what its delegate is asked and told (https://developer.apple.com/documentation/appkit/nsmatrix). The state after each step was
// observed on macOS 26.7.3, where these steps give the same in all four modes. Prints PASS.
// Build: clang -framework AppKit appkit-matrix-editing.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static NSMutableString *messages;
static int failures, mode;
static BOOL refusesBegin, refusesEnd;
static NSWindow *window;
static NSMatrix *matrix;
static NSTextField *other;

@interface Delegate : NSObject
@end
@implementation Delegate
- (BOOL) control: (NSControl *) control textShouldBeginEditing: (NSText *) text { [messages appendString: @"begin? "]; return !refusesBegin; }
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) text { [messages appendString: @"end? "]; return !refusesEnd; }
- (void) controlTextDidBeginEditing: (NSNotification *) note { [messages appendString: @"began "]; }
- (void) controlTextDidChange: (NSNotification *) note { [messages appendString: @"changed "]; }
- (void) controlTextDidEndEditing: (NSNotification *) note { [messages appendString: @"ended "]; }
@end
static Delegate *delegate;

static int indexOf(id cell) {
    NSUInteger index = cell != nil ? [[matrix cells] indexOfObjectIdenticalTo: cell] : NSNotFound;
    return index == NSNotFound ? -1 : (int) index;
}

// Compares the messages since the last call, the index of the selected cell, the text being edited (nil: none) and the texts of
// the cells.
static void expect(const char *step, NSString *expected, int selected, NSString *edited, NSString *texts) {
    NSString *now = [[matrix currentEditor] string];
    NSString *all = [[[matrix cells] valueForKey: @"stringValue"] componentsJoinedByString: @" "];
    if (![messages isEqual: expected] || indexOf([matrix selectedCell]) != selected || !(now == edited || [now isEqual: edited]) ||
        ![all isEqual: texts]) {
        printf("FAIL mode %d, %s: \"%s\", selected %d, edited %s, cells %s\n", mode, step, [messages UTF8String],
               indexOf([matrix selectedCell]), now != nil ? [now UTF8String] : "nothing", [all UTF8String]);
        failures++;
    }
    [messages setString: @""];
}

static void holds(const char *step, BOOL good) {
    if (!good) {
        printf("FAIL mode %d, %s\n", mode, step);
        failures++;
    }
}

static NSTextView *editor(void) {
    return (NSTextView *) [matrix currentEditor];
}

static void type(NSString *string) {
    [editor() insertText: string replacementRange: NSMakeRange(NSNotFound, 0)];
}

// Three rows of two cells with the texts a to f
static void make(void) {
    NSTextFieldCell *prototype = [[[NSTextFieldCell alloc] initTextCell: @""] autorelease];
    int i;

    refusesBegin = refusesEnd = NO;
    [window makeFirstResponder: nil];
    [matrix removeFromSuperview];
    [matrix release];
    [prototype setEditable: YES];
    matrix = [[NSMatrix alloc] initWithFrame: NSMakeRect(10, 100, 200, 100) mode: mode prototype: prototype numberOfRows: 3
                             numberOfColumns: 2];
    [matrix setCellSize: NSMakeSize(80, 20)];
    for (i = 0; i < 6; i++)
        [[[matrix cells] objectAtIndex: i] setStringValue: [@"abcdef" substringWithRange: NSMakeRange(i, 1)]];
    [matrix setDelegate: (id) delegate];
    [[window contentView] addSubview: matrix];
    [messages setString: @""];
}

static NSCell *cellAt(int index) {
    return [[matrix cells] objectAtIndex: index];
}

static void testFocus(void) {
    make();
    expect("new", @"", -1, nil, @"a b c d e f");
    [matrix setKeyCell: cellAt(2)];
    [window makeFirstResponder: matrix];
    expect("focus", @"", 0, @"a", @"a b c d e f");
    [window makeFirstResponder: nil];
    expect("leave", @"ended ", 0, nil, @"a b c d e f");

    make();
    [cellAt(0) setEnabled: NO];
    [cellAt(1) setEditable: NO];
    [window makeFirstResponder: matrix];
    expect("focus, two cells not for editing", @"", 2, @"c", @"a b c d e f");

    make();
    [matrix selectText: nil];
    expect("selectText:", @"", 0, @"a", @"a b c d e f");
}

static void testSelection(void) {
    make();
    [matrix selectCellAtRow: 1 column: 1];
    expect("select", @"", 3, @"d", @"a b c d e f");
    [matrix selectText: nil];
    expect("selectText: while editing", @"ended ", 3, @"d", @"a b c d e f");

    make();
    holds("selectTextAtRow:column: returns the cell", [matrix selectTextAtRow: 2 column: 0] == cellAt(4));
    expect("selectTextAtRow:column:", @"", 4, @"e", @"a b c d e f");
    refusesBegin = YES;
    type(@"x");
    expect("type, refused", @"begin? ", 4, @"e", @"a b c d e f");
    refusesBegin = NO;
    type(@"x");
    [messages setString: @""];
    refusesEnd = YES;
    holds("refused: returns the matrix", [matrix selectTextAtRow: 0 column: 1] == (id) matrix);
    holds("refused: goes on editing", [[editor() string] isEqual: @"x"] && [matrix selectedCell] == cellAt(4) && [messages isEqual: @"end? "]);
    [messages setString: @""];
    [matrix selectCellAtRow: 0 column: 0];
    holds("select, refused", [[editor() string] isEqual: @"x"] && [matrix selectedCell] == cellAt(4) && [messages isEqual: @"end? "]);
    [messages setString: @""];
    refusesEnd = NO;
    [matrix selectTextAtRow: 0 column: 1];
    expect("end allowed", @"end? ended ", 1, @"b", @"a b c d x f");
    holds("no such cell: returns the matrix", [matrix selectTextAtRow: 9 column: 9] == (id) matrix);
    type(@"y");
    [messages setString: @""];
    [matrix selectCellAtRow: 2 column: 1];
    expect("select another cell", @"end? ended ", 5, @"f", @"a y c d x f");

    make();
    [cellAt(3) setEnabled: NO];
    holds("a disabled cell", [matrix selectTextAtRow: 1 column: 1] == nil);
    [matrix selectCellAtRow: 1 column: 1];
    expect("select a disabled cell", @"", 3, nil, @"a b c d e f");

    make();
    [cellAt(3) setEditable: NO];
    [cellAt(3) setSelectable: NO];
    holds("a cell without selectable text", [matrix selectTextAtRow: 1 column: 1] == nil);
    [matrix selectCellAtRow: 1 column: 1];
    expect("select a cell without selectable text", @"", 3, nil, @"a b c d e f");
    [cellAt(3) setSelectable: YES];
    [matrix selectCellAtRow: 1 column: 1];
    expect("select a cell with selectable text", @"", 3, @"d", @"a b c d e f");

    make();
    [cellAt(3) setSelectable: NO];
    [matrix selectTextAtRow: 0 column: 0];
    holds("a plain cell, while editing", [matrix selectTextAtRow: 1 column: 1] == nil);
    expect("ends editing", @"ended ", 0, nil, @"a b c d e f");

    make();
    [matrix removeFromSuperview];
    holds("without a window: returns the matrix", [matrix selectTextAtRow: 1 column: 0] == (id) matrix);
    [cellAt(3) setSelectable: NO];
    [matrix selectCellAtRow: 1 column: 1];
    expect("without a window, select a plain cell", @"", 3, nil, @"a b c d e f");
}

// The field and the matrix share the field editor: the field has to finish, and can refuse.
static void testOtherControl(void) {
    make();
    [other setDelegate: (id) delegate];
    [other setStringValue: @""];
    [window makeFirstResponder: other];
    [(NSTextView *) [other currentEditor] insertText: @"typed" replacementRange: NSMakeRange(NSNotFound, 0)];
    [messages setString: @""];
    refusesEnd = YES;
    [matrix selectCellAtRow: 1 column: 1];
    expect("select while a field is edited, refused", @"end? ", -1, nil, @"a b c d e f");
    holds("the field goes on", [other currentEditor] != nil && [window firstResponder] == [other currentEditor]);
    holds("selectTextAtRow:column:, refused by the field", [matrix selectTextAtRow: 1 column: 1] == (id) matrix);
    [messages setString: @""];
    refusesEnd = NO;
    [matrix selectCellAtRow: 1 column: 1];
    expect("select while a field is edited", @"end? ended ", 3, @"d", @"a b c d e f");
    holds("the field has finished", [other currentEditor] == nil);
    type(@"x");
    holds("the field keeps its text", [[other stringValue] isEqual: @"typed"]);
    [other setDelegate: nil];
}

// The text stays with the cell that is edited when cells before it come and go.
static void testMovedCell(void) {
    make();
    [matrix selectTextAtRow: 1 column: 1];
    type(@"x");
    [matrix removeRow: 0];
    type(@"y");
    [window makeFirstResponder: nil];
    holds("removeRow:", [[[[matrix cells] valueForKey: @"stringValue"] componentsJoinedByString: @" "] isEqual: @"c xy e f"]);

    make();
    [matrix selectTextAtRow: 1 column: 1];
    type(@"x");
    [matrix insertRow: 0];
    type(@"y");
    [window makeFirstResponder: nil];
    holds("insertRow:", [[[[matrix cells] valueForKey: @"stringValue"] componentsJoinedByString: @" "] hasSuffix: @"a b c xy e f"]);

    make();
    [matrix selectTextAtRow: 1 column: 1];
    type(@"x");
    [messages setString: @""];
    [matrix selectAll: nil];
    type(@"y");
    [window makeFirstResponder: nil];
    holds("selectAll:", [[[[matrix cells] valueForKey: @"stringValue"] componentsJoinedByString: @" "] isEqual: @"a b c xy e f"]);
}

// A value set by the program is not lost.
static void testValue(void) {
    make();
    [matrix selectCellAtRow: 1 column: 1];
    [[matrix selectedCell] setStringValue: @"s"];
    expect("set the value of the edited cell", @"", 3, @"s", @"a b c s e f");
    [editor() setSelectedRange: NSMakeRange(1, 0)];
    type(@"t");
    [messages setString: @""];
    [window makeFirstResponder: nil];
    expect("type after that", @"end? ended ", 3, nil, @"a b c st e f");

    make();
    [cellAt(3) setObjectValue: [NSNumber numberWithInt: 7]];
    [matrix selectCellAtRow: 1 column: 1];
    [window makeFirstResponder: nil];
    expect("a number", @"ended ", 3, nil, @"a b c 7 e f");

    // the program puts the value back after text that the formatter refuses
    make();
    [cellAt(3) setFormatter: [[[NSNumberFormatter alloc] init] autorelease]];
    [cellAt(3) setIntValue: 5];
    [matrix selectCellAtRow: 1 column: 1];
    [editor() selectAll: nil];
    type(@"x");
    [cellAt(3) setIntValue: 5];
    holds("a value after invalid text", [[editor() string] isEqual: @"5"]);
    [matrix setDelegate: nil];

    // refused, and forced to end
    make();
    [matrix selectTextAtRow: 0 column: 0];
    type(@"x");
    [messages setString: @""];
    refusesEnd = YES;
    [window endEditingFor: nil];
    refusesEnd = NO;
    holds("the forced end asks", [messages isEqual: @"end? "]);
    [messages setString: @""];
    holds("the cell is not emptied", [[cellAt(0) stringValue] length] == 1);
    holds("nothing covers the cells", [[matrix subviews] count] == 0);
    [matrix selectCellAtRow: 1 column: 0];
    holds("goes on with another cell", [[editor() string] isEqual: @"c"] && [messages length] == 0);
}

static void testTab(void) {
    make();
    [matrix selectTextAtRow: 0 column: 0];
    [editor() insertTab: nil];
    expect("Tab", @"ended ", 1, @"b", @"a b c d e f");
    type(@"x");
    [messages setString: @""];
    refusesEnd = YES;
    [editor() insertTab: nil];
    holds("Tab, refused", [[editor() string] isEqual: @"x"] && [matrix selectedCell] == cellAt(1) && [messages isEqual: @"end? "]);
    refusesEnd = NO;
    [messages setString: @""];
    [cellAt(2) setEnabled: NO];
    [cellAt(3) setEditable: NO];
    [cellAt(3) setSelectable: NO];
    [editor() insertTab: nil];
    expect("Tab over two cells", @"end? ended ", 4, @"e", @"a x c d e f");
    [editor() insertBacktab: nil];
    expect("Backtab over two cells", @"ended ", 1, @"x", @"a x c d e f");

    make();
    [matrix setTabKeyTraversesCells: NO];
    [matrix selectTextAtRow: 0 column: 0];
    [editor() insertTab: nil];
    expect("Tab does not traverse", @"ended ", 1, @"b", @"a b c d e f");

    make();
    [other setNextKeyView: matrix];
    [matrix setNextKeyView: other];
    [matrix selectTextAtRow: 2 column: 1];
    [editor() insertTab: nil];
    expect("Tab from the last cell", @"ended ", 5, nil, @"a b c d e f");
    holds("the next view is edited", [other currentEditor] != nil && [window firstResponder] == [other currentEditor]);
    [matrix selectTextAtRow: 0 column: 0];
    holds("the field has finished again", [other currentEditor] == nil);
    [editor() insertBacktab: nil];
    expect("Backtab from the first cell", @"ended ", 0, nil, @"a b c d e f");
    holds("the previous view is edited", [other currentEditor] != nil && [window firstResponder] == [other currentEditor]);
    [other setNextKeyView: nil];
}

static void click(int row, int column) {
    NSRect frame = [matrix cellFrameAtRow: row column: column];
    NSPoint point = [matrix convertPoint: NSMakePoint(NSMidX(frame), NSMidY(frame)) toView: nil];
    NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: point modifierFlags: 0 timestamp: 0
                                   windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
    NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: point modifierFlags: 0 timestamp: 0
                                 windowNumber: [window windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0];
    [NSApp postEvent: up atStart: NO];
    [matrix mouseDown: down];
}

// List mode is left out: see tests/appkit-matrix-list-mode-click.m.
static void testClick(void) {
    make();
    click(1, 1);
    expect("click", @"", 3, @"d", @"a b c d e f");
    [editor() selectAll: nil];
    type(@"x");
    [messages setString: @""];
    refusesEnd = YES;
    click(0, 0);
    holds("click, refused", [[editor() string] isEqual: @"x"] && [matrix selectedCell] == cellAt(3) && [messages isEqual: @"end? "]);
    [messages setString: @""];
    refusesEnd = NO;
    click(0, 0);
    expect("click another cell", @"end? ended ", 0, @"a", @"a b c x e f");
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        messages = [[NSMutableString alloc] init];
        delegate = [[Delegate alloc] init];
        window = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSTitledWindowMask
                                               backing: NSBackingStoreBuffered defer: NO];
        other = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 100, 24)] autorelease];
        [[window contentView] addSubview: other];
        for (mode = NSRadioModeMatrix; mode <= NSTrackModeMatrix; mode++) {
            testFocus();
            testSelection();
            testOtherControl();
            testMovedCell();
            testValue();
            testTab();
            if (mode != NSListModeMatrix)
                testClick();
        }

        make();
        @autoreleasepool {
            Delegate *gone = [[Delegate alloc] init];
            [matrix setDelegate: (id) gone];
            [gone release];
        }
        holds("a released delegate reads nil", [matrix delegate] == nil);
        [window makeFirstResponder: matrix];
        type(@"x");
        holds("and gets no messages", [messages length] == 0);

        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
