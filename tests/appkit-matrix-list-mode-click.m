// Verifies a click in an NSListModeMatrix does not start inline text editing, even when the
// cells are editable (NSTextFieldCell and NSBrowserCell), while a click in the other modes still edits an
// editable cell, NSBrowserCell included. Compared with macOS 26.7.3 and 10.14.4 (black box, same events).
// Built without ARC: clang -framework AppKit appkit-matrix-list-mode-click.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures;
#define EXPECT(cond) do { \
        if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); g_failures++; } \
    } while (0)

static void clickRowViaWindow(NSWindow *win, NSMatrix *matrix, NSInteger row) {
    NSRect rowRect = [matrix cellFrameAtRow:row column:0];
    NSPoint clickInMatrix = NSMakePoint(NSMidX(rowRect), NSMidY(rowRect));
    NSPoint clickInWin = [matrix convertPoint:clickInMatrix toView:nil];

    NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown
                                       location:clickInWin
                                  modifierFlags:0
                                      timestamp:1.0
                                   windowNumber:[win windowNumber]
                                        context:nil
                                    eventNumber:1
                                     clickCount:1
                                       pressure:1.0];
    NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp
                                     location:clickInWin
                                modifierFlags:0
                                    timestamp:1.01
                                 windowNumber:[win windowNumber]
                                      context:nil
                                  eventNumber:2
                                   clickCount:1
                                     pressure:0.0];
    [NSApp postEvent:up atStart:NO];
    [win sendEvent:down];
}

static NSMatrix *makeMatrix(NSWindow *win, NSMatrixMode mode, NSCell *proto, NSRect frame) {
    [proto setEditable:YES];
    NSMatrix *matrix = [[[NSMatrix alloc] initWithFrame:frame
                                                   mode:mode
                                              prototype:proto
                                           numberOfRows:3
                                        numberOfColumns:1] autorelease];
    [[matrix cellAtRow:0 column:0] setStringValue:@"Alpha"];
    [[matrix cellAtRow:1 column:0] setStringValue:@"Beta"];
    [[matrix cellAtRow:2 column:0] setStringValue:@"Gamma"];
    [matrix setKeyCell:[matrix cellAtRow:0 column:0]];
    [[win contentView] addSubview:matrix];
    return matrix;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 400)
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO] autorelease];

        // Events reach a window that is on screen only (macOS ignores them otherwise).
        [NSApp activateIgnoringOtherApps:YES];
        [win makeKeyAndOrderFront:nil];

        // 1. List mode, editable NSBrowserCell: a click does not start editing.
        NSMatrix *browserList = makeMatrix(win, NSListModeMatrix,
                [[[NSBrowserCell alloc] initTextCell:@""] autorelease], NSMakeRect(10, 10, 200, 100));
        clickRowViaWindow(win, browserList, 1);
        EXPECT([browserList currentEditor] == nil);

        // 2. List mode, editable NSTextFieldCell: same.
        NSMatrix *textList = makeMatrix(win, NSListModeMatrix,
                [[[NSTextFieldCell alloc] initTextCell:@""] autorelease], NSMakeRect(10, 130, 200, 100));
        clickRowViaWindow(win, textList, 2);
        EXPECT([textList currentEditor] == nil);

        // 3. Radio and highlight modes: a click on an editable cell, NSBrowserCell included, edits it.
        NSMatrix *browserRadio = makeMatrix(win, NSRadioModeMatrix,
                [[[NSBrowserCell alloc] initTextCell:@""] autorelease], NSMakeRect(10, 250, 200, 100));
        clickRowViaWindow(win, browserRadio, 1);
        EXPECT([browserRadio currentEditor] != nil);
        EXPECT([browserRadio selectedRow] == 1);
        [win makeFirstResponder:nil];

        NSMatrix *textHighlight = makeMatrix(win, NSHighlightModeMatrix,
                [[[NSTextFieldCell alloc] initTextCell:@""] autorelease], NSMakeRect(10, 300, 200, 90));
        clickRowViaWindow(win, textHighlight, 2);
        EXPECT([textHighlight currentEditor] != nil);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
