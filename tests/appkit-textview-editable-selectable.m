/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * A text view that is editable is also selectable, and one that is not selectable is not editable
 * (the coupling NSCell documents). The last setter wins its own side:
 * -setEditable:YES makes the view selectable, -setSelectable:NO makes it not editable, while
 * -setEditable:NO and -setSelectable:YES leave the other flag as it was.
 *
 * Expected values are the read-backs observed on macOS 26.1 through the public API (tier 2, Mac probe P32,
 * section 1, 16 rows: setters applied as editable then selectable, and as selectable then editable, for
 * every combination of the two flags). No display needed. No ARC. Prints PASS/FAIL lines.
 */
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL ok, const char *what) {
    printf("%s: %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok)
        failures++;
}

// P32 section 1: the flags read back after the two setters, for editable-first and selectable-first.
static const struct {
    int e, s;
    int editableFirst[2];   // {editable, selectable} read back after setEditable:e then setSelectable:s
    int selectableFirst[2]; // after setSelectable:s then setEditable:e
} rows[] = {
    {1, 1, {1, 1}, {1, 1}},
    {1, 0, {0, 0}, {1, 1}},
    {0, 1, {0, 1}, {0, 1}},
    {0, 0, {0, 0}, {0, 0}},
};

static void checkRow(int e, int s, BOOL editableFirst, const int *want) {
    char line[160];
    NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];

    if (editableFirst) {
        [view setEditable: e];
        [view setSelectable: s];
    } else {
        [view setSelectable: s];
        [view setEditable: e];
    }
    snprintf(line, sizeof line, "%s e=%d s=%d reads back editable %d selectable %d (want %d %d)",
             editableFirst ? "set ed,sel" : "set sel,ed", e, s, [view isEditable], [view isSelectable], want[0],
             want[1]);
    expect([view isEditable] == want[0] && [view isSelectable] == want[1], line);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        for (size_t i = 0; i < sizeof rows / sizeof rows[0]; i++) {
            checkRow(rows[i].e, rows[i].s, YES, rows[i].editableFirst);
            checkRow(rows[i].e, rows[i].s, NO, rows[i].selectableFirst);
        }

        NSTextView *view = [[[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)] autorelease];
        expect([view isEditable] && [view isSelectable], "a new text view is editable and selectable");
        // Drop registration follows a change of -setEditable: for a view in a window (a new view has none, macOS 26.7.3
        // and 10.14.4).
        NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                        styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered
                                                            defer: NO] autorelease];
        [window setReleasedWhenClosed: NO];
        [[window contentView] addSubview: view];
        [view setEditable: NO];
        [view setEditable: YES];
        expect([[view registeredDraggedTypes] count] > 0, "an editable view accepts drops");
        [view setSelectable: NO];
        expect(![view isEditable] && ![view isSelectable], "setSelectable:NO on an editable view clears editable");
        expect([[view registeredDraggedTypes] count] == 0, "a view made not editable by setSelectable:NO accepts no drops");
        [view setSelectable: YES];
        expect(![view isEditable] && [view isSelectable], "setSelectable:YES does not make a view editable");
        [view setEditable: YES];
        expect([view isEditable] && [view isSelectable], "setEditable:YES keeps it selectable");
        [view setEditable: NO];
        expect(![view isEditable] && [view isSelectable], "setEditable:NO leaves it selectable");
    }
    printf("%s\n", failures ? "FAILED" : "ALL PASSED");
    return failures != 0;
}
