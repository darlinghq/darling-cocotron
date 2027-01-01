// CFLAGS: -framework AppKit -framework Foundation
/*
 * Guest test: after Return a text field is edited again with all of its text selected, unless its action
 * moved the focus, and leaving the field then ends the editing once more (public API on macOS 26.7.3).
 * A field without an action in a dialog also presses the default button, once. A field in a table view ends its
 * editing there. The edited cell of a cell-based table does too; Darling leaves the window as first responder,
 * where macOS leaves the table. For Darling only: -sendEvent: does not reach the button on macOS.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL pass, const char *of, const char *what) {
    fprintf(stderr, "%s %s: %s\n", pass ? "PASS" : "FAIL", of, what);
    if (!pass) failures++;
}

@interface Target : NSObject <NSTableViewDataSource> {
  @public
    int actions, ends, presses;
    BOOL removes, invalidates;
    NSResponder *focus;
}
- (void) act: (id) sender;
- (void) ended: (NSNotification *) note;
@end

@implementation Target
- (void) act: (id) sender {
    actions++;
    if (removes)
        [sender removeFromSuperview];
    if (invalidates)
        [sender setStringValue: @"n/a"];
    if (focus != nil)
        [[sender window] makeFirstResponder: focus];
}
- (void) ended: (NSNotification *) note { ends++; }
- (void) press: (id) sender { presses++; }
- (void) closeWindow: (id) sender { [[sender window] close]; }
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table { return 2; }
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return @"abc";
}
- (void) tableView: (NSTableView *) table setObjectValue: (id) value
    forTableColumn: (NSTableColumn *) column row: (NSInteger) row {
}
@end

// Rejects "n/a" and shows one character more in the editor than in the field.
@interface PlusFormatter : NSFormatter
@end

@implementation PlusFormatter
- (NSString *) stringForObjectValue: (id) value { return [value description]; }
- (NSString *) editingStringForObjectValue: (id) value { return [[value description] stringByAppendingString: @"+"]; }
- (BOOL) getObjectValue: (id *) value forString: (NSString *) string errorDescription: (NSString **) error {
    if ([string isEqualToString: @"n/a"])
        return NO;
    *value = [string hasSuffix: @"+"] ? [string substringToIndex: [string length] - 1] : string;
    return YES;
}
@end

static NSWindow *window(void) {
    return [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                       styleMask: NSTitledWindowMask
                                         backing: NSBackingStoreBuffered
                                           defer: NO];
}

static void testField(Class class, const char *name, BOOL moves) {
    NSWindow *win = window();
    Target *target = [[[Target alloc] init] autorelease];
    NSTextField *field = [[[class alloc] initWithFrame: NSMakeRect(10, 100, 150, 24)] autorelease];
    NSTextField *other = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 20, 150, 24)] autorelease];
    [[win contentView] addSubview: field];
    [[win contentView] addSubview: other];
    [field setStringValue: @"abc"];
    [field setTarget: target];
    [field setAction: @selector(act:)];
    target->focus = moves ? other : nil;
    [win makeFirstResponder: field];
    [[NSNotificationCenter defaultCenter] addObserver: target selector: @selector(ended:)
                                                 name: NSControlTextDidEndEditingNotification object: field];

    [(NSTextView *) [field currentEditor] insertNewline: nil];
    expect(target->ends == 1 && target->actions == 1, name, "Return ends the editing and sends the action once");
    if (moves) {
        expect([field currentEditor] == nil && [other currentEditor] != nil, name,
               "the focus stays where the action put it");
    } else {
        NSText *editor = [field currentEditor];
        expect(editor != nil && [win firstResponder] == editor, name, "the field is edited again");
        expect(NSEqualRanges([editor selectedRange], NSMakeRange(0, 3)), name, "all of its text is selected");
        [win makeFirstResponder: other];
        expect(target->ends == 2 && [field currentEditor] == nil, name, "leaving the field ends the editing");
    }
    [[NSNotificationCenter defaultCenter] removeObserver: target];
    [win close];
}

// The whole path in a dialog: one Return ends the editing, presses the button and selects the field again,
// unless the button closed the window.
static void testDialog(BOOL closes) {
    const char *name = closes ? "dialog that the button closes" : "dialog";
    NSWindow *win = window();
    [win setReleasedWhenClosed: NO];
    Target *target = [[[Target alloc] init] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 150, 24)] autorelease];
    NSButton *button = [[[NSButton alloc] initWithFrame: NSMakeRect(200, 20, 80, 24)] autorelease];
    [button setTarget: target];
    [button setAction: closes ? @selector(closeWindow:) : @selector(press:)];
    [[win contentView] addSubview: field];
    [[win contentView] addSubview: button];
    [win setDefaultButtonCell: [button cell]];
    [field setStringValue: @"abc"];
    [win orderFront: nil];
    [win makeFirstResponder: field];
    [[NSNotificationCenter defaultCenter] addObserver: target selector: @selector(ended:)
                                                 name: NSControlTextDidEndEditingNotification object: field];

    [win sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                 windowNumber: [win windowNumber] context: nil characters: @"\r"
                  charactersIgnoringModifiers: @"\r" isARepeat: NO keyCode: 36]];
    expect(target->ends == 1, name, "Return ends the editing");
    if (closes) {
        expect(![win isVisible] && [field currentEditor] == nil, name, "the closed window's field is not edited");
    } else {
        NSText *editor = [field currentEditor];
        expect(target->presses == 1, name, "the default button is pressed once");
        expect(editor != nil && NSEqualRanges([editor selectedRange], NSMakeRange(0, 3)), name,
               "the field is edited again with its text selected");
    }
    [[NSNotificationCenter defaultCenter] removeObserver: target];
    [win close];
}

static void testActionRemovesField(void) {
    NSWindow *win = window();
    Target *target = [[[Target alloc] init] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 150, 24)] autorelease];
    [[win contentView] addSubview: field];
    [field setTarget: target];
    [field setAction: @selector(act:)];
    target->removes = YES;
    [win makeFirstResponder: field];
    [(NSTextView *) [field currentEditor] insertNewline: nil];
    expect(target->actions == 1 && [field currentEditor] == nil, "action that removes the field", "no editor");
    [win close];
}

// The secure field's editor is not the window's field editor; ending its editing leaves the field in focus too.
static void testSecureAbort(BOOL endedBefore) {
    const char *name = endedBefore ? "secure field after -endEditingFor: nil" : "secure field given a new value";
    NSWindow *win = window();
    NSTextField *field = [[[NSSecureTextField alloc] initWithFrame: NSMakeRect(10, 100, 150, 24)] autorelease];
    [[win contentView] addSubview: field];
    [win makeFirstResponder: field];
    if (endedBefore)
        [win endEditingFor: nil];
    [field setStringValue: @"xyz"];
    expect([field currentEditor] == nil && [win firstResponder] == field, name, "the field has the focus");
    [win close];
}

// A value the formatter rejects must not keep the focus in the field.
static void testInvalidValue(BOOL invalidates) {
    const char *name = invalidates ? "action that sets an invalid value" : "formatter with a longer editing string";
    NSWindow *win = window();
    Target *target = [[[Target alloc] init] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 100, 150, 24)] autorelease];
    NSTextField *other = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 20, 150, 24)] autorelease];
    [[win contentView] addSubview: field];
    [[win contentView] addSubview: other];
    [field setFormatter: [[[PlusFormatter alloc] init] autorelease]];
    [field setStringValue: @"abc"];
    [field setTarget: target];
    [field setAction: @selector(act:)];
    target->invalidates = invalidates;
    [win makeFirstResponder: field];
    [(NSTextView *) [field currentEditor] insertNewline: nil];
    expect(target->actions == 1, name, "Return sends the action");
    if (!invalidates)
        expect([field currentEditor] != nil && NSEqualRanges([[field currentEditor] selectedRange], NSMakeRange(0, 4)),
               name, "all of the editor's text is selected");
    expect([win makeFirstResponder: other] && [other currentEditor] != nil, name, "another field takes the focus");
    [win close];
}

static void testInTableView(void) {
    NSWindow *win = window();
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(10, 10, 200, 100)] autorelease];
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 150, 24)] autorelease];
    [[win contentView] addSubview: table];
    [table addSubview: field];
    [win makeFirstResponder: field];
    [(NSTextView *) [field currentEditor] insertNewline: nil];
    expect([field currentEditor] == nil, "field in a table view", "Return leaves it");
    [win close];
}

static void testTableCell(void) {
    NSWindow *win = window();
    Target *target = [[[Target alloc] init] autorelease];
    NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(10, 10, 200, 100)] autorelease];
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier: @"c"] autorelease];
    [column setWidth: 180];
    [table addTableColumn: column];
    [table setDataSource: target];
    [[win contentView] addSubview: table];
    [table reloadData];
    [win makeFirstResponder: table];
    [table selectRowIndexes: [NSIndexSet indexSetWithIndex: 0] byExtendingSelection: NO];
    [table editColumn: 0 row: 0 withEvent: nil select: YES];
    NSTextView *editor = (NSTextView *) [table currentEditor];
    expect(editor != nil, "table cell", "the cell is edited");
    [editor insertNewline: nil];
    expect([table currentEditor] == nil && [table editedRow] == -1 && [win firstResponder] == win, "table cell",
           "Return ends the editing as before");
    [table setDataSource: nil];
    [win close];
}

int main(void) {
    alarm(60);
    @autoreleasepool {
        [NSApplication sharedApplication];
        testField([NSTextField class], "text field", NO);
        testField([NSSecureTextField class], "secure field", NO);
        testField([NSSearchField class], "search field", NO);
        testField([NSComboBox class], "combo box", NO);
        testField([NSTextField class], "action that moves the focus", YES);
        testDialog(NO);
        testDialog(YES);
        testActionRemovesField();
        testSecureAbort(NO);
        testSecureAbort(YES);
        testInvalidValue(NO);
        testInvalidValue(YES);
        testInTableView();
        testTableCell();
    }
    _exit(failures ? 1 : 0);
}
