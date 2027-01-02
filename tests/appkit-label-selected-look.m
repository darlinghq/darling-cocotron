// SPDX-License-Identifier: MIT
// Copyright (C) 2027 Lubos Dolezel
//
// Selecting the text of a selectable label does not change how the label looks: one that draws no background shows the
// window behind its text (-[NSTextField drawsBackground]), and its lines break where they did, between characters
// for NSLineBreakByCharWrapping, while the next field edited, with word wrapping, breaks between words again.
// Only a field being edited has a focus ring. macOS 10.14.4 does the same. Needs a display.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void expect(BOOL condition, const char *what) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", what);
        failures++;
    }
}

static NSTextField *makeField(NSView *content, CGFloat y, NSLineBreakMode mode) {
    NSTextField *field = [[[NSTextField alloc] initWithFrame: NSMakeRect(20, y, 200, 70)] autorelease];
    [field setBordered: NO];
    [field setBezeled: NO];
    [field setDrawsBackground: NO];
    [field setEditable: NO];
    [field setSelectable: YES];
    [field setLineBreakMode: mode];
    [field setStringValue: @"wwwwwww wwwwwwwwwwwwwwwwwwwwwww w"];
    [content addSubview: field];
    return field;
}

// Ends the editing of the field before, as a click in another one does.
static void edit(NSTextField *field) {
    [[field window] makeFirstResponder: nil];
    [field selectText: nil];
    expect([field currentEditor] != nil, "the field has an editor");
}

static NSLineBreakMode editorMode(NSTextField *field) {
    NSTextView *editor = (NSTextView *) [field currentEditor];
    NSParagraphStyle *style = [[editor textStorage] attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
    return style != nil ? [style lineBreakMode] : NSLineBreakByWordWrapping;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSApplication sharedApplication];
    NSWindow *window = [[[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 240, 200)
                                                    styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered
                                                        defer: NO] autorelease];
    [window setReleasedWhenClosed: NO];
    NSTextField *characters = makeField([window contentView], 110, NSLineBreakByCharWrapping);
    NSTextField *words = makeField([window contentView], 20, NSLineBreakByWordWrapping);
    [window makeKeyAndOrderFront: nil];

    edit(characters);
    NSTextView *editor = (NSTextView *) [characters currentEditor];
    expect(![editor drawsBackground], "the editor draws no background");
    for (NSView *view = [editor superview]; view != nil && view != characters; view = [view superview])
        if ([view isKindOfClass: [NSClipView class]])
            expect(![(NSClipView *) view drawsBackground], "nor does the view around it");
    expect(editorMode(characters) == NSLineBreakByCharWrapping, "the editor breaks lines between characters");

    expect(NSIsEmptyRect([characters focusRingMaskBounds]), "a label has no focus ring");

    edit(words);
    expect(editorMode(words) == NSLineBreakByWordWrapping, "the next one breaks them between words");

    // also where there is no text yet
    edit(characters);
    [words setEditable: YES];
    [words setStringValue: @""];
    edit(words);
    expect(NSEqualRects([words focusRingMaskBounds], [words bounds]), "a field being edited has a focus ring");
    [(NSTextView *) [words currentEditor] insertText: @"typed" replacementRange: NSMakeRange(0, 0)];
    expect(editorMode(words) == NSLineBreakByWordWrapping, "text typed into an empty field breaks between words");

    if (failures == 0)
        printf("PASS appkit-label-selected-look\n");
    [pool drain];
    return failures != 0;
}
