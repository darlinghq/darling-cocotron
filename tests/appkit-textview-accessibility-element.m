// Copyright (C) 2026 Darling contributors
//
// A text view is an accessibility element. The one in which a control is edited is not told of besides the control.
// No window is shown.
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#include <stdio.h>

static int failures;

#define EXPECT(condition, what)                                                                     \
    do {                                                                                            \
        BOOL ok = (condition);                                                                      \
        printf("%s: %s\n", ok ? "PASS" : "FAIL", what);                                             \
        failures += !ok;                                                                            \
    } while (0)

@interface Data : NSObject <NSTableViewDataSource>
@end
@implementation Data
- (NSInteger) numberOfRowsInTableView: (NSTableView *) table {
    return 1;
}
- (id) tableView: (NSTableView *) table objectValueForTableColumn: (NSTableColumn *) column row: (NSInteger) row {
    return @"text";
}
- (void) tableView: (NSTableView *) table setObjectValue: (id) value forTableColumn: (NSTableColumn *) column row: (NSInteger) row {
}
@end

// How often an object of the class is among the element's children and theirs. Every one is an element.
static int count(id element, Class class) {
    int found = 0;
    if (![element respondsToSelector: @selector(accessibilityChildren)])
        return 0;
    for (id child in [element accessibilityChildren])
        found += [child isKindOfClass: class] + count(child, class);
    return found;
}

static NSWindow *makeWindow(void) {
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered
                                                        defer: YES] autorelease];
    [window setReleasedWhenClosed: NO];
    return window;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSRect frame = NSMakeRect(10, 10, 200, 60);
        NSWindow *window = makeWindow();
        NSView *content = [window contentView];

        NSTextView *text = [[[NSTextView alloc] initWithFrame: frame] autorelease];
        EXPECT([text isAccessibilityElement] && ![text accessibilityIsIgnored], "a text view is an element");
        EXPECT([[text accessibilityRole] isEqual: NSAccessibilityTextAreaRole], "it is a text area");
        [text setString: @"text"];
        [content addSubview: text];
        EXPECT([[content accessibilityChildren] isEqual: [NSArray arrayWithObject: text]], "its view tells of it");
        EXPECT([text accessibilityParent] == window, "its parent is the window");
        EXPECT([[text accessibilityValue] isEqual: @"text"], "its value is its text");
        [text setEditable: NO];
        EXPECT([text isAccessibilityElement], "also when it is not editable");
        [text setSelectable: NO];
        EXPECT([text isAccessibilityElement], "nor selectable");
        [text setAccessibilityElement: NO];
        [text setAccessibilityRole: NSAccessibilityGroupRole];
        EXPECT(![text isAccessibilityElement] && [[text accessibilityRole] isEqual: NSAccessibilityGroupRole],
               "a program can change that");
        EXPECT([[content accessibilityChildren] count] == 0, "then its view does not tell of it");

        window = makeWindow();
        NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame: frame] autorelease];
        text = [[[NSTextView alloc] initWithFrame: frame] autorelease];
        [scroll setDocumentView: text];
        [[window contentView] addSubview: scroll];
        EXPECT(count([window contentView], [NSTextView class]) == 1, "one in a scroll view is told of once");

        // Controls that are being edited
        Class classes[] = {[NSTextField class], [NSSecureTextField class], [NSSearchField class], [NSComboBox class]};
        for (int i = 0; i < 4; i++) {
            window = makeWindow();
            content = [window contentView];
            NSTextField *field = [[[classes[i] alloc] initWithFrame: frame] autorelease];
            [field setStringValue: @"text"];
            [content addSubview: field];
            printf("%s\n", class_getName(classes[i]));
            int cells = count(content, [NSCell class]);
            EXPECT([[content accessibilityChildren] containsObject: [field cell]], "a view tells of the cell");
            [window makeFirstResponder: field];
            NSTextView *editor = (NSTextView *) [field currentEditor];
            EXPECT([editor isDescendantOf: field], "the editor is inside the control");
            EXPECT(count(content, [NSTextView class]) == 0, "it is not told of");
            EXPECT(count(content, [NSCell class]) == cells, "and the cell as before");
            EXPECT([editor isAccessibilityElement], "but it is an element");
            [window makeFirstResponder: nil];
            EXPECT(count(content, [NSTextView class]) == 0 && count(content, [NSCell class]) == cells, "nor afterwards");
        }

        window = makeWindow();
        content = [window contentView];
        NSTableView *table = [[[NSTableView alloc] initWithFrame: frame] autorelease];
        Data *data = [[[Data alloc] init] autorelease];
        [table addTableColumn: [[[NSTableColumn alloc] initWithIdentifier: @"column"] autorelease]];
        [table setDataSource: data];
        [content addSubview: table];
        [table reloadData];
        [window makeFirstResponder: table];
        [table editColumn: 0 row: 0 withEvent: nil select: YES];
        EXPECT([table currentEditor] != nil, "a table is being edited");
        EXPECT(count(content, [NSTextView class]) == 0, "the editor of a table is not told of");
        [window makeFirstResponder: nil];
        [table setDataSource: nil];

        // A text view that belongs to no control, though it is a field editor
        window = makeWindow();
        content = [window contentView];
        text = (NSTextView *) [window fieldEditor: YES forObject: nil];
        [content addSubview: text];
        EXPECT([[content accessibilityChildren] isEqual: [NSArray arrayWithObject: text]], "a field editor elsewhere is told of");
    }
    printf("%d failures\n", failures);
    return failures != 0;
}
