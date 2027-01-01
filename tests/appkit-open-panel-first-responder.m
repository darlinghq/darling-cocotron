// The keys of an open panel go to its file list, as on macOS 10.14.4, where the first responder of a shown
// open panel is its file browser: typing selects a file there, and a place of the sidebar is never chosen by it.
// The test works in a folder it creates in /tmp.
//
// Build: clang -fobjc-arc appkit-open-panel-first-responder.m -framework AppKit -framework Foundation
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

static NSOutlineView *outlineViewIn(NSView *view) {
    if ([view isKindOfClass: [NSOutlineView class]])
        return (NSOutlineView *) view;
    for (NSView *subview in [view subviews]) {
        NSOutlineView *found = outlineViewIn(subview);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSArray *tablesIn(NSView *view) {
    NSMutableArray *tables = [NSMutableArray array];
    if ([view isKindOfClass: [NSTableView class]])
        [tables addObject: view];
    for (NSView *subview in [view subviews])
        [tables addObjectsFromArray: tablesIn(subview)];
    return tables;
}

int main(void) {
    @autoreleasepool {
        setvbuf(stdout, NULL, _IONBF, 0);
        [NSApplication sharedApplication];
        [NSApp activateIgnoringOtherApps: YES];

        char template[] = "/tmp/open-panel-keys.XXXXXX";
        if (!mkdtemp(template))
            return 2;
        NSString *directory = [NSString stringWithUTF8String: template];
        for (NSString *name in @[ @"aaa", @"ddd", @"mmm" ])
            [[NSData data] writeToFile: [directory stringByAppendingPathComponent: name] atomically: NO];

        NSOpenPanel *panel = [NSOpenPanel openPanel];
        [panel setDirectoryURL: [NSURL fileURLWithPath: directory]];
        __block int failures = 0;
        NSTimer *timer = [NSTimer timerWithTimeInterval: 1 repeats: NO block: ^(NSTimer *t) {
            NSOutlineView *list = outlineViewIn([panel contentView]);
            if ([panel firstResponder] != list) {
                printf("FAIL: the file list is not the first responder\n");
                failures++;
            }
            NSEvent *d = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                    timestamp: 0 windowNumber: [panel windowNumber] context: nil characters: @"d"
                    charactersIgnoringModifiers: @"d" isARepeat: NO keyCode: 2];
            [panel sendEvent: d];
            NSInteger row = [list selectedRow];
            if (row < 0 || ![[[list itemAtRow: row] lastPathComponent] isEqual: @"ddd"]) {
                printf("FAIL: typing did not select the file\n");
                failures++;
            }
            if (![[[panel directoryURL] path] isEqual: directory]) {
                printf("FAIL: typing changed the folder\n");
                failures++;
            }
            // a click on a place of the sidebar leaves the keys where they were
            NSOutlineView *other = list;
            for (NSTableView *table in tablesIn([panel contentView])) {
                if (table == other)
                    continue;
                NSRect rect = [table rectOfRow: 0];
                NSPoint point = [table convertPoint: NSMakePoint(NSMinX(rect) + 20, NSMidY(rect)) toView: nil];
                NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: point modifierFlags: 0
                        timestamp: 0 windowNumber: [panel windowNumber] context: nil eventNumber: 0
                        clickCount: 1 pressure: 0];
                NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: point modifierFlags: 0
                        timestamp: 0 windowNumber: [panel windowNumber] context: nil eventNumber: 0
                        clickCount: 1 pressure: 1];
                [NSApp postEvent: up atStart: NO];
                [panel sendEvent: down];
                if ([panel firstResponder] == table) {
                    printf("FAIL: the sidebar took the keys\n");
                    failures++;
                }
            }
            [panel cancel: nil];
        }];
        [[NSRunLoop currentRunLoop] addTimer: timer forMode: NSModalPanelRunLoopMode];
        [panel runModal];

        [[NSFileManager defaultManager] removeItemAtPath: directory error: NULL];
        if (failures)
            printf("%d failures\n", failures);
        else
            printf("PASS\n");
        return failures != 0;
    }
}
