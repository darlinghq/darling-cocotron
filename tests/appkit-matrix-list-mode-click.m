// Verifies NSMatrix in NSListModeMatrix (and with NSBrowserCell) selects on
// single click and on becoming first responder instead of immediately entering
// inline text editing.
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

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *win = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 260)
                                                     styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered
                                                         defer:NO] autorelease];

        // 1. NSBrowserCell prototype in NSListModeMatrix with an existing keyCell.
        NSBrowserCell *proto = [[[NSBrowserCell alloc] initTextCell:@""] autorelease];
        [proto setEditable:YES];
        NSMatrix *matrix = [[[NSMatrix alloc] initWithFrame:NSMakeRect(10, 10, 200, 100)
                                                       mode:NSListModeMatrix
                                                  prototype:proto
                                               numberOfRows:3
                                            numberOfColumns:1] autorelease];
        [[matrix cellAtRow:0 column:0] setStringValue:@"Alpha"];
        [[matrix cellAtRow:1 column:0] setStringValue:@"Beta"];
        [[matrix cellAtRow:2 column:0] setStringValue:@"Gamma"];
        [matrix setKeyCell:[matrix cellAtRow:0 column:0]];
        [[win contentView] addSubview:matrix];

        clickRowViaWindow(win, matrix, 1);
        EXPECT([matrix selectedRow] == 1);
        EXPECT([matrix currentEditor] == nil);

        // 2. Plain editable NSTextFieldCell in NSListModeMatrix with existing keyCell.
        NSTextFieldCell *tfProto = [[[NSTextFieldCell alloc] initTextCell:@""] autorelease];
        [tfProto setEditable:YES];
        NSMatrix *listMatrix = [[[NSMatrix alloc] initWithFrame:NSMakeRect(10, 130, 200, 100)
                                                           mode:NSListModeMatrix
                                                      prototype:tfProto
                                                   numberOfRows:3
                                                numberOfColumns:1] autorelease];
        [[listMatrix cellAtRow:0 column:0] setStringValue:@"One"];
        [[listMatrix cellAtRow:1 column:0] setStringValue:@"Two"];
        [[listMatrix cellAtRow:2 column:0] setStringValue:@"Three"];
        [listMatrix setKeyCell:[listMatrix cellAtRow:0 column:0]];
        [[win contentView] addSubview:listMatrix];

        clickRowViaWindow(win, listMatrix, 2);
        EXPECT([listMatrix selectedRow] == 2);
        EXPECT([listMatrix currentEditor] == nil);
    }
    if (g_failures) {
        fprintf(stderr, "FAIL: %d failure(s)\n", g_failures);
        return 1;
    }
    printf("PASS\n");
    return 0;
}
