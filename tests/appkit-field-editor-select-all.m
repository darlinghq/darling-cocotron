/*
 Copyright (C) 2026 Lubos Dolezel

 Licensed under the MIT license, the same as the rest of this project.
*/
// Edit > Select All in an editable text field. The responder that validates the menu item is the field editor, so it must
// answer YES whenever the field it edits is editable, with or without text, however the field editor and the cell came to be.
// Observed on macOS 26.1 with the mac probe p32-selectall-validation.m (sections 1, 3, 4, 5 and 6): the field editor of an
// editable field enables select all with and without text, and a cell archived with the editable bit alone decodes as
// editable and selectable. Also the documentation of NSCell isEditable ("When the value is true, the text of the cell is also made
// selectable") and of NSTextView ("Text views are by default both editable and selectable"), the observation in
// appkit-cell-editable-selectable.m that an editable cell is selectable, and the observation in
// appkit-textview-selection-commands.m that a selectable text view enables select all.
//  - editable_field_with_text and delegate_editor (characterization, they also pass without the fix): the field editor of
//    an editable field with text enables select all, also one that the window's delegate supplies
//    (windowWillReturnFieldEditor:toObject:), even one that was made unselectable before.
//  - empty_field (in editable_field_with_text): the same for an empty field.
//  - decoded_editable_cell: a cell archived with the editable bit and without the selectable bit (a nib may carry
//    that pair) is selectable once decoded, so its field editor is.
// Needs a display (an NSTextField connects to the window server in Darling).
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static int failures;
#define CHECK(c, ...) do { if (!(c)) { failures++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

@interface EditorDelegate : NSObject <NSWindowDelegate> {
@public
    NSTextView *editor;
}
@end
@implementation EditorDelegate
- (id) windowWillReturnFieldEditor: (NSWindow *) window toObject: (id) client {
    return editor;
}
@end

static BOOL validateSelectAll(NSText *editor) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle: @"Select All" action: @selector(selectAll:) keyEquivalent: @"a"];
    BOOL result = [(NSTextView *) editor validateMenuItem: item];
    [item release];
    return result;
}

static NSWindow *makeWindow(NSTextField *field, id delegate) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                   styleMask: NSTitledWindowMask
                                                     backing: NSBackingStoreBuffered
                                                       defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setDelegate: delegate];
    [[window contentView] addSubview: field];
    return window;
}

// Starts editing and returns the field editor, or nil.
static NSTextView *beginEditing(NSWindow *window, NSTextField *field) {
    [window makeFirstResponder: field];
    NSText *editor = [field currentEditor];
    return [editor isKindOfClass: [NSTextView class]] ? (NSTextView *) editor : nil;
}

static void editable_field_with_text(void) {
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 200, 22)];
    [field setEditable: YES];
    NSWindow *window = makeWindow(field, nil);

    [field setStringValue: @"abc"];
    NSTextView *editor = beginEditing(window, field);
    CHECK(editor != nil, "editable_field_with_text: no field editor");
    CHECK([editor isSelectable], "editable_field_with_text: the field editor of an editable field is not selectable");
    CHECK(validateSelectAll(editor), "editable_field_with_text: select all is disabled with text");
    [window makeFirstResponder: window];

    // Observed on macOS 26.1 (mac probe p32-selectall-validation.m, section 5): the field editor of an empty editable field
    // enables select all, as the one with text does.
    [field setStringValue: @""];
    editor = beginEditing(window, field);
    CHECK(editor != nil, "editable_field_with_text: no field editor for the empty field");
    CHECK(editor != nil && validateSelectAll(editor), "empty_field: select all is disabled in an empty editable field");
    [window makeFirstResponder: window];
    [window close];
    [window release];
    [field release];
}

static void delegate_editor(void) {
    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 200, 22)];
    [field setEditable: YES];
    EditorDelegate *delegate = [[EditorDelegate alloc] init];
    delegate->editor = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 22)];
    NSWindow *window = makeWindow(field, delegate);

    [field setStringValue: @"abc"];
    NSTextView *editor = beginEditing(window, field);
    CHECK(editor == delegate->editor, "delegate_editor: the delegate's editor is not used");
    CHECK(validateSelectAll(editor), "delegate_editor: select all is disabled with text");
    [window makeFirstResponder: window];

    [delegate->editor setSelectable: NO];
    editor = beginEditing(window, field);
    CHECK(editor == delegate->editor, "delegate_editor: the delegate's editor is not used (unselectable before)");
    CHECK([editor isSelectable], "delegate_editor: an editable field leaves its editor unselectable");
    CHECK(validateSelectAll(editor), "delegate_editor: select all is disabled with text (unselectable before)");
    [window makeFirstResponder: window];
    [window setDelegate: nil];
    [window close];
    [window release];
    [field release];
    [delegate->editor release];
    [delegate release];
}

static id decodeCell(unsigned flags) {
    NSDictionary *cell = @{
        @"$class": [NSDictionary dictionaryWithObject: @3 forKey: @"CF$UID"],
        @"NSCellFlags": @(flags), @"NSCellFlags2": @0, @"NSContents": [NSDictionary dictionaryWithObject: @2 forKey: @"CF$UID"],
    };
    NSDictionary *classDict = @{@"$classname": @"NSTextFieldCell", @"$classes": @[@"NSTextFieldCell", @"NSActionCell", @"NSCell", @"NSObject"]};
    // Objects: 0 $null, 1 cell, 2 title, 3 class
    NSDictionary *archive = @{
        @"$archiver": @"NSKeyedArchiver", @"$version": @100000,
        @"$top": @{@"root": [NSDictionary dictionaryWithObject: @1 forKey: @"CF$UID"]},
        @"$objects": @[@"$null", cell, @"abc", classDict],
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList: archive format: NSPropertyListXMLFormat_v1_0 options: 0 error: NULL];
    return [NSKeyedUnarchiver unarchiveObjectWithData: data];
}

static void decoded_editable_cell(void) {
    // NSCellFlags words as Interface Builder lays them out: bit 28 editable, bit 21 selectable, bits 26-27 the cell type (1 = text).
    NSTextFieldCell *cell = decodeCell(0x14000000);
    CHECK([cell isKindOfClass: [NSTextFieldCell class]], "decoded_editable_cell: decoded %s", [[cell description] UTF8String]);
    CHECK([cell isEditable], "decoded_editable_cell: the editable bit is lost");
    CHECK([cell isSelectable], "decoded_editable_cell: an editable cell decoded without the selectable bit is not selectable");

    NSTextFieldCell *both = decodeCell(0x14200000);
    CHECK([both isEditable] && [both isSelectable], "decoded_editable_cell: editable and selectable bits are not both kept");
    NSTextFieldCell *selectableOnly = decodeCell(0x04200000);
    CHECK(![selectableOnly isEditable] && [selectableOnly isSelectable], "decoded_editable_cell: a selectable-only cell changed");
    NSTextFieldCell *neither = decodeCell(0x04000000);
    CHECK(![neither isEditable] && ![neither isSelectable], "decoded_editable_cell: a plain cell changed");

    NSTextField *field = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 200, 22)];
    [field setCell: decodeCell(0x14000000)];
    NSWindow *window = makeWindow(field, nil);
    NSTextView *editor = beginEditing(window, field);
    CHECK(editor != nil, "decoded_editable_cell: no field editor");
    CHECK(validateSelectAll(editor), "decoded_editable_cell: select all is disabled with text");
    [window makeFirstResponder: window];
    [window close];
    [window release];
    [field release];
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        editable_field_with_text();
        delegate_editor();
        decoded_editable_cell();
    }
    printf("field editor select all: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
