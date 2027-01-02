// CFLAGS: -framework AppKit -framework Foundation
// Copyright (C) 2027 Lubos Dolezel
//
// A window has one field editor, and one control owns it at a time: which control that is, what the others keep, and which
// delegate messages and notifications are sent when editing moves on. Passes on macOS 10.14.4 and 26.7.3. Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static NSMutableString *events;
static NSTextField *first, *second;
static BOOL refuses;
static NSResponder *focusAtEnd;
static id moveAtEnd;

#define CHECK(name, ...) do { \
    BOOL pass_ = (__VA_ARGS__); \
    fprintf(stderr, "%s %s\n", pass_ ? "PASS" : "FAIL", name); \
    if (!pass_) { failures++; fprintf(stderr, "  events: %s\n", [events UTF8String]); } \
} while (0)

// The events since the last time
static BOOL saw(NSString *expected) {
    BOOL same = [events isEqualToString: expected];
    if (!same)
        fprintf(stderr, "  expected \"%s\", got \"%s\"\n", [expected UTF8String], [events UTF8String]);
    [events setString: @""];
    return same;
}

static void note(NSString *event) {
    [events appendFormat: @"%@%@", [events length] > 0 ? @" " : @"", event];
}

static NSString *nameOf(id object) {
    return object == first ? @"first" : object == second ? @"second" : @"other";
}

@interface Recorder : NSObject <NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate> {
  @public
    NSMutableDictionary *values;
}
@end

@implementation Recorder
- (BOOL) control: (NSControl *) control isValidObject: (id) value {
    note([NSString stringWithFormat: @"valid(%@,%@)", nameOf(control), value]);
    return YES;
}
- (BOOL) control: (NSControl *) control textShouldEndEditing: (NSText *) editor {
    note([NSString stringWithFormat: @"should(%@)", nameOf(control)]);
    return !refuses;
}
- (void) controlTextDidEndEditing: (NSNotification *) notification {
    NSControl *control = [notification object];
    note([NSString stringWithFormat: @"end(%@%@)", nameOf(control), [control currentEditor] != nil ? @"" : @" without editor"]);
    focusAtEnd = [[control window] firstResponder];
    if (moveAtEnd != nil)
        [[control window] makeFirstResponder: moveAtEnd];
}
- (void) act: (id) sender {
    note([NSString stringWithFormat: @"action(%@)", nameOf(sender)]);
}
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 2;
}
- (id) keyForColumn: (NSTableColumn *) column row: (NSInteger) row {
    return [NSString stringWithFormat: @"%@%d", [column identifier], (int) row];
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    id key = [self keyForColumn: column row: row];
    id value = [values objectForKey: key];
    return value != nil ? value : key;
}
- (void) tableView: (NSTableView *) table setObjectValue: (id) value forTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    note([NSString stringWithFormat: @"set(%@,%@)", [self keyForColumn: column row: row], value]);
    [values setObject: value forKey: [self keyForColumn: column row: row]];
}
@end

static Recorder *recorder;

static NSWindow *makeWindow(Class class) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    first = [[[class alloc] initWithFrame: NSMakeRect(10, 260, 150, 24)] autorelease];
    second = [[[class alloc] initWithFrame: NSMakeRect(10, 220, 150, 24)] autorelease];
    [first setStringValue: @"alpha"];
    [second setStringValue: @"beta"];
    for (NSTextField *field in [NSArray arrayWithObjects: first, second, nil]) {
        [[window contentView] addSubview: field];
        [field setDelegate: recorder];
        [field setTarget: recorder];
        [field setAction: @selector(act:)];
    }
    refuses = NO;
    [events setString: @""];
    return window;
}

// As the user types, over what is selected
static void type(NSWindow *window, NSString *text) {
    NSTextView *editor = (NSTextView *) [window firstResponder];
    [editor insertText: text replacementRange: NSMakeRange(NSNotFound, 0)];
}

static BOOL edits(NSTextField *field, NSString *text) {
    NSTextView *editor = (NSTextView *) [field currentEditor];
    NSTextField *other = field == first ? second : first;
    return editor != nil && [[field window] firstResponder] == editor && [editor delegate] == (id) field && [other currentEditor] == nil &&
           [[editor string] isEqualToString: text];
}

static BOOL selectsAll(NSTextField *field) {
    NSText *editor = [field currentEditor];
    return editor != nil && NSEqualRanges([editor selectedRange], NSMakeRange(0, [[editor string] length]));
}

static void testMoving(Class class) {
    NSWindow *window = makeWindow(class);

    [first selectText: nil];
    CHECK("selectText: edits the field", edits(first, @"alpha") && selectsAll(first) && saw(@""));
    [second selectText: nil];
    CHECK("selectText: on another field takes the editor", edits(second, @"beta") && selectsAll(second));
    CHECK("nothing was typed: only the end is announced", saw(@"end(first)"));
    CHECK("each field keeps its text", [[first stringValue] isEqualToString: @"alpha"] && [[second stringValue] isEqualToString: @"beta"]);

    [window makeFirstResponder: first];
    CHECK("makeFirstResponder: takes the editor", edits(first, @"alpha") && selectsAll(first));
    [events setString: @""];
    type(window, @"x");
    [second selectText: nil];
    CHECK("the typed text stays in its field", edits(second, @"beta") && [[first stringValue] isEqualToString: @"x"]);
    CHECK("the delegate is asked after the value, then hears of the end", saw(@"valid(first,x) should(first) end(first)"));
    [events setString: @""];

    [second selectText: nil];
    CHECK("selecting the same field again ends the editing and starts it", edits(second, @"beta") && selectsAll(second) && saw(@"end(second)"));

    [second abortEditing];
    CHECK("abortEditing is silent, and the window has the focus",
          [second currentEditor] == nil && [window firstResponder] == window && saw(@""));
    [first selectText: nil];
    type(window, @"y");
    [first validateEditing];
    CHECK("validateEditing stores the text and goes on", edits(first, @"y") && [[first stringValue] isEqualToString: @"y"] && saw(@""));
    [window endEditingFor: second];
    CHECK("endEditingFor: ends the editing of any control", [first currentEditor] == nil && [window firstResponder] == window);
    CHECK("and announces it", saw(@"valid(first,y) should(first) end(first)"));

    [first selectText: nil];
    [events setString: @""];
    [first removeFromSuperview];
    CHECK("a field that leaves the window ends its editing", [window firstResponder] == window && [first currentEditor] == nil && saw(@"end(first)"));
    [window close];
    [window release];
}

static void testRefusing(void) {
    NSWindow *window = makeWindow([NSTextField class]);

    [first selectText: nil];
    type(window, @"x");
    refuses = YES;
    CHECK("makeFirstResponder: fails when the delegate refuses", ![window makeFirstResponder: second] && edits(first, @"x"));
    CHECK("no end is announced", saw(@"valid(first,x) should(first)"));
    [second selectText: nil];
    CHECK("selectText: takes the editor all the same", edits(second, @"beta"));
    CHECK("without announcing an end", saw(@"valid(first,x) should(first)"));
    refuses = NO;
    [window close];
    [window release];
}

static void testEndHandler(void) {
    NSWindow *window = makeWindow([NSTextField class]);

    [first selectText: nil];
    NSResponder *editor = [window firstResponder];
    [second selectText: nil];
    CHECK("the editor is the first responder while the end is announced", focusAtEnd == editor);
    [(NSTextView *) [window firstResponder] insertNewline: nil];
    CHECK("after Return the window is", focusAtEnd == window);
    CHECK("the end comes before the action", saw(@"end(first) end(second) action(second)"));
    CHECK("the field is edited again", edits(second, @"beta") && selectsAll(second));
    [events setString: @""];
    [second setNextKeyView: nil];
    moveAtEnd = second;
    [first selectText: nil];
    moveAtEnd = nil;
    CHECK("selectText: wins over a focus moved by the handler", edits(first, @"alpha"));
    [window close];
    [window release];
}

// A lone field has nowhere to go
static void testTab(Class class) {
    NSWindow *window = makeWindow(class);
    [second removeFromSuperview];

    [first selectText: nil];
    [(NSTextView *) [window firstResponder] insertTab: nil];
    CHECK("Tab without another view edits the field again", edits(first, @"alpha") && selectsAll(first) && saw(@"end(first)"));
    [(NSTextView *) [window firstResponder] insertBacktab: nil];
    CHECK("so does Backtab", edits(first, @"alpha") && selectsAll(first) && saw(@"end(first)"));
    [(NSTextView *) [window firstResponder] insertNewline: nil];
    CHECK("and Return", edits(first, @"alpha") && selectsAll(first) && saw(@"end(first) action(first)"));
    [window close];
    [window release];
}

static void testCellTable(void) {
    NSWindow *window = makeWindow([NSTextField class]);
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(10, 10, 380, 200)] autorelease];
    for (NSString *name in [NSArray arrayWithObjects: @"a", @"fixed", @"b", nil]) {
        NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: name] autorelease];
        [column setWidth: 100];
        [column setEditable: ![name isEqualToString: @"fixed"]];
        [table addTableColumn: column];
    }
    [[window contentView] addSubview: table];
    [table setDataSource: recorder];
    [table setDelegate: recorder];
    [table reloadData];

    [first selectText: nil];
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 1] byExtendingSelection: NO];
    [table editColumn: 0 row: 1 withEvent: nil select: YES];
    NSTextView *editor = (NSTextView *) [window firstResponder];
    CHECK("editing a cell ends the field's editing", [first currentEditor] == nil && [table editedRow] == 1 && [table editedColumn] == 0 &&
          [table currentEditor] == (NSText *) editor && [[editor string] isEqualToString: @"a1"]);
    CHECK("the field announced it", saw(@"end(first)"));

    type(window, @"n");
    [(NSTextView *) [window firstResponder] insertTab: nil];
    CHECK("the table stores the value after the end", saw(@"valid(other,n) should(other) end(other) set(a1,n)"));
    CHECK("Tab goes to the next column that can be edited", [table editedRow] == 1 && [table editedColumn] == 2 &&
          [[[table currentEditor] string] isEqualToString: @"b1"]);
    [(NSTextView *) [window firstResponder] insertBacktab: nil];
    CHECK("Backtab goes back", [table editedRow] == 1 && [table editedColumn] == 0 && [[[table currentEditor] string] isEqualToString: @"n"]);
    CHECK("a value nobody changed is not stored", saw(@"end(other)"));
    [(NSTextView *) [window firstResponder] insertNewline: nil];
    CHECK("Return leaves the focus to the table", [table editedRow] == -1 && [table currentEditor] == nil && [window firstResponder] == table);
    [events setString: @""];

    [first selectText: nil];
    type(window, @"x");
    refuses = YES;
    [table editColumn: 0 row: 1 withEvent: nil select: YES];
    CHECK("a refusing field keeps the editor from the table", edits(first, @"x") && [table editedRow] == -1);
    refuses = NO;
    [window close];
    [window release];
}

@interface ViewMaker : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@end

@implementation ViewMaker
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 2;
}
// A label, a field, and the text field of the cell view
- (NSView *) tableView: (NSTableView *) table viewForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    NSTableCellView *view = [[[NSTableCellView alloc] initWithFrame: NSMakeRect(0, 0, 300, 20)] autorelease];
    NSString *names[] = {@"label", @"one", @"two"};
    for (int i = 0; i < 3; i++) {
        NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(100 * i, 0, 90, 20)] autorelease];
        [field setStringValue: names[i]];
        [field setEditable: i > 0];
        [view addSubview: field];
        if (i == 2)
            [view setTextField: field];
    }
    return view;
}
@end

static void testViewTable(void) {
    NSWindow *window = makeWindow([NSTextField class]);
    ViewMaker *maker = [[ViewMaker alloc] init];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(10, 10, 380, 200)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"v"] autorelease];
    [column setWidth: 300];
    [table addTableColumn: column];
    [[window contentView] addSubview: table];
    [table setDataSource: maker];
    [table setDelegate: maker];
    [table reloadData];

    [first selectText: nil];
    [table editColumn: 0 row: 1 withEvent: nil select: NO];
    NSTextView *editor = (NSTextView *) [window firstResponder];
    BOOL edits = [first currentEditor] == nil && [editor isKindOfClass: [NSTextView class]];
    CHECK("the first editable field of the cell view is edited, all selected",
          edits && [[editor string] isEqualToString: @"one"] && NSEqualRanges([editor selectedRange], NSMakeRange(0, 3)));
    CHECK("the table itself edits nothing", [table editedRow] == -1 && [table editedColumn] == -1 && [table currentEditor] == nil);
    if (edits)
        [editor insertNewline: nil];
    CHECK("Return leaves the focus to the table", [window firstResponder] == table);
    [table setDataSource: nil];
    [table setDelegate: nil];
    [window close];
    [window release];
    [maker release];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        events = [[NSMutableString alloc] init];
        recorder = [[Recorder alloc] init];
        recorder->values = [[NSMutableDictionary alloc] init];
        fprintf(stderr, "text fields\n");
        testMoving([NSTextField class]);
        testRefusing();
        testEndHandler();
        testTab([NSTextField class]);
        fprintf(stderr, "secure fields\n");
        testMoving([NSSecureTextField class]);
        testTab([NSSecureTextField class]);
        fprintf(stderr, "table\n");
        testCellTable();
        fprintf(stderr, "view-based table\n");
        testViewTable();
        fprintf(stderr, "%s\n", failures == 0 ? "OK" : "FAILED");
    }
    return failures != 0;
}
