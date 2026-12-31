// Copyright (C) 2026 Lubos Dolezel
//
// A click on a disabled combo box does not start tracking in its cell.
// https://developer.apple.com/documentation/appkit/nscontrol/isenabled
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures, tracks;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

@interface TrackingComboCell : NSComboBoxCell
@end
@implementation TrackingComboCell
- (BOOL) trackMouse: (NSEvent *) event inRect: (NSRect) bounds ofView: (NSView *) view untilMouseUp: (BOOL) flag {
    tracks++;
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSComboBox *box = [[NSComboBox alloc] initWithFrame: NSMakeRect(0, 0, 120, 26)];
        [box setCell: [[TrackingComboCell alloc] initTextCell: @""]];
        NSEvent *click = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown
                                            location: NSMakePoint(105, 12)
                                       modifierFlags: 0
                                           timestamp: 1
                                        windowNumber: 0
                                             context: nil
                                         eventNumber: 1
                                          clickCount: 1
                                            pressure: 1];

        [box setEnabled: NO];
        [box mouseDown: click];
        CHECK(tracks == 0);
        [box setEnabled: YES];
        [box mouseDown: click];
        CHECK(tracks == 1);

        printf(failures ? "FAILED: %d checks\n" : "OK\n", failures);
        return failures != 0;
    }
}
