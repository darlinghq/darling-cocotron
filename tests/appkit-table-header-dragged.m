// NSTableHeaderView -draggedColumn and -draggedDistance return -1 and 0.0 when
// idle, report the active column index and signed horizontal drag delta during a
// column-reorder drag, leave state idle when reordering is denied, and reset on
// mouse-up or exception unwind.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface DenyReorderDelegate : NSObject <NSTableViewDelegate>
@end

@implementation DenyReorderDelegate
- (BOOL) tableView: (NSTableView *) tableView
shouldReorderColumn: (NSInteger) columnIndex
          toColumn: (NSInteger) newColumnIndex
{
    (void) tableView;
    (void) columnIndex;
    (void) newColumnIndex;
    return NO;
}
@end

@interface HeaderSpyWindow : NSWindow {
@public
    NSTableHeaderView *spyHeader;
    NSInteger seenColumns[2];
    CGFloat seenDistances[2];
    int queries;
    BOOL throwAfterFirstDrag;
    int step;
}
@end

@implementation HeaderSpyWindow
- (NSEvent *) nextEventMatchingMask: (NSUInteger) mask {
    (void) mask;
    NSPoint loc = NSMakePoint(100, 12);
    NSEventType type = NSLeftMouseUp;
    if (step == 0) {
        loc = NSMakePoint(150, 12);
        type = NSLeftMouseDragged;
    } else if (step == 1) {
        seenColumns[0] = [spyHeader draggedColumn];
        seenDistances[0] = [spyHeader draggedDistance];
        queries = 1;
        if (throwAfterFirstDrag) {
            step++;
            [NSException raise: @"TestDragAbort" format: @"abort drag"];
        }
        loc = NSMakePoint(100, 12);
        type = NSLeftMouseDragged;
    } else if (step == 2) {
        seenColumns[1] = [spyHeader draggedColumn];
        seenDistances[1] = [spyHeader draggedDistance];
        queries = 2;
        loc = NSMakePoint(100, 12);
        type = NSLeftMouseUp;
    }
    step++;
    return [NSEvent mouseEventWithType: type
                              location: loc
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: [self windowNumber]
                               context: nil
                           eventNumber: step
                            clickCount: 1
                              pressure: 1.0];
}
@end

static NSEvent *mouseDownAt(NSWindow *win, CGFloat x) {
    return [NSEvent mouseEventWithType: NSLeftMouseDown
                              location: NSMakePoint(x, 12)
                         modifierFlags: 0
                             timestamp: 0
                          windowNumber: [win windowNumber]
                               context: nil
                           eventNumber: 0
                            clickCount: 1
                              pressure: 1.0];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        HeaderSpyWindow *win = [[[HeaderSpyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 120)
                                                                   styleMask: NSWindowStyleMaskBorderless
                                                                     backing: NSBackingStoreBuffered
                                                                       defer: NO] autorelease];
        [win setReleasedWhenClosed: NO];

        NSTableView *table = [[[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)] autorelease];
        [table setAllowsColumnReordering: YES];
        [table setAllowsColumnResizing: NO];
        NSTableColumn *c0 = [[[NSTableColumn alloc] initWithIdentifier: @"a"] autorelease];
        [c0 setWidth: 80];
        NSTableColumn *c1 = [[[NSTableColumn alloc] initWithIdentifier: @"b"] autorelease];
        [c1 setWidth: 80];
        [table addTableColumn: c0];
        [table addTableColumn: c1];

        NSTableHeaderView *header = [[[NSTableHeaderView alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)] autorelease];
        [header setTableView: table];
        [table setHeaderView: header];
        [[win contentView] addSubview: header];
        win->spyHeader = header;

        // Idle defaults
        CHECK([header draggedColumn] == -1, "idle draggedColumn is -1");
        CHECK([header draggedDistance] == 0.0, "idle draggedDistance is 0.0");

        // Drag column 1 (x=83..166): down at 120 -> drag to 150 (+30) -> drag to 100 (-20) -> up at 100
        [header mouseDown: mouseDownAt(win, 120)];
        CHECK(win->queries == 2, "two drag queries ran");
        CHECK(win->seenColumns[0] == 1, "first drag query reports column 1");
        CHECK(fabs(win->seenDistances[0] - 30.0) < 0.5, "first drag delta is +30");
        CHECK(win->seenColumns[1] == 1, "second drag query reports column 1");
        CHECK(fabs(win->seenDistances[1] - (-20.0)) < 0.5, "second drag delta is -20");
        CHECK([header draggedColumn] == -1, "draggedColumn resets to -1 after mouseUp");
        CHECK([header draggedDistance] == 0.0, "draggedDistance resets to 0.0 after mouseUp");

        // Delegate denying reorder leaves draggedColumn/draggedDistance idle
        DenyReorderDelegate *deny = [[[DenyReorderDelegate alloc] init] autorelease];
        [table setDelegate: deny];
        win->step = 0;
        win->queries = 0;
        [header mouseDown: mouseDownAt(win, 120)];
        CHECK(win->seenColumns[0] == -1, "denied drag keeps draggedColumn -1");
        CHECK(win->seenDistances[0] == 0.0, "denied drag keeps draggedDistance 0.0");
        [table setDelegate: nil];

        // Exception during drag still clears drag state via @finally
        win->step = 0;
        win->queries = 0;
        win->throwAfterFirstDrag = YES;
        BOOL caught = NO;
        @try {
            [header mouseDown: mouseDownAt(win, 120)];
        } @catch (NSException *e) {
            caught = [[e name] isEqualToString: @"TestDragAbort"];
        }
        CHECK(caught, "test exception propagated");
        CHECK(win->seenColumns[0] == 1, "drag state was active before exception");
        CHECK([header draggedColumn] == -1, "draggedColumn reset after exception unwind");
        CHECK([header draggedDistance] == 0.0, "draggedDistance reset after exception unwind");

        [win close];
    }
    printf(failures ? "FAIL appkit-table-header-dragged\n" : "PASS appkit-table-header-dragged\n");
    return failures != 0;
}
