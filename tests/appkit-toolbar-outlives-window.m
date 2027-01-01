// Copyright (C) 2026 Lubos Dolezel
//
// An NSToolbar does not own its window: it is released with the window and, when
// something else keeps it, it no longer refers to the window once that is gone.
// Toolbars with the same identifier follow each other's appearance (sizeMode,
// displayMode), and a toolbar that outlived its window reached the freed window
// when another toolbar of that identifier changed.
// Needs a window system (X11 or Wayland).
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
#define CHECK(cond, ...) do { if (!(cond)) { failures++; fprintf(stderr, "FAIL line %d: ", __LINE__); fprintf(stderr, __VA_ARGS__); fputc('\n', stderr); } } while (0)

static int windowsFreed, toolbarsFreed;

@interface TWindow : NSWindow
@end
@implementation TWindow
- (void) dealloc {
    windowsFreed++;
    [super dealloc];
}
@end

@interface TToolbar : NSToolbar
@end
@implementation TToolbar
- (void) dealloc {
    toolbarsFreed++;
    [super dealloc];
}
@end

@interface TDelegate : NSObject <NSToolbarDelegate>
@end
@implementation TDelegate
- (NSArray *) toolbarAllowedItemIdentifiers: (NSToolbar *) toolbar { return @[@"one"]; }
- (NSArray *) toolbarDefaultItemIdentifiers: (NSToolbar *) toolbar { return @[@"one"]; }
- (NSToolbarItem *) toolbar: (NSToolbar *) toolbar itemForItemIdentifier: (NSString *) identifier willBeInsertedIntoToolbar: (BOOL) flag {
    NSToolbarItem *item = [[[NSToolbarItem alloc] initWithItemIdentifier: identifier] autorelease];
    [item setLabel: @"One"];
    return item;
}
@end

// The application releases the windows nobody owns any more between events, so a closed window is
// deallocated after the owner's release and a few passes of the event loop.
static void settle(void) {
    for (int i = 0; i < 4; i++) {
        @autoreleasepool {
            [NSApp nextEventMatchingMask: NSEventMaskAny
                               untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                  inMode: NSDefaultRunLoopMode
                                 dequeue: YES];
        }
    }
}

// The owner closes the window and lets go of it.
static void destroyWindow(TWindow *window) {
    [window close];
    [window release];
    settle();
}

static TWindow *newWindow(NSToolbar *toolbar) {
    TWindow *window = [[TWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200)
                                                 styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                   backing: NSBackingStoreBuffered
                                                     defer: NO];
    [window setReleasedWhenClosed: NO];
    [window setToolbar: toolbar];
    return window;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        TDelegate *delegate = [[TDelegate alloc] init];

        // A toolbar that only the window owns goes away with the window.
        @autoreleasepool {
            TToolbar *toolbar = [[TToolbar alloc] initWithIdentifier: @"toolbar-owned"];
            [toolbar setDelegate: delegate];
            TWindow *window = newWindow(toolbar);
            [toolbar release];
            CHECK(toolbarsFreed == 0, "the window keeps its toolbar");
            destroyWindow(window);
        }
        CHECK(windowsFreed == 1, "the window was freed");
        CHECK(toolbarsFreed == 1, "the toolbar is released with its window (freed %d)", toolbarsFreed);

        // A toolbar that something else keeps survives its window, and the window's
        // death does not leave it pointing at freed memory: a sibling with the same
        // identifier changing its appearance reaches it.
        TToolbar *kept;
        @autoreleasepool {
            kept = [[TToolbar alloc] initWithIdentifier: @"toolbar-shared"];
            [kept setDelegate: delegate];
            TWindow *window = newWindow(kept);
            destroyWindow(window);
        }
        CHECK(windowsFreed == 2, "the second window was freed");
        CHECK(toolbarsFreed == 1, "a toolbar with another owner survives the window");
        @autoreleasepool {
            // Reuse the freed memory the way an application does.
            NSMutableArray *noise = [NSMutableArray array];
            for (int i = 0; i < 64; i++)
                [noise addObject: [NSArray arrayWithObject: @(i)]];

            NSToolbar *sibling = [[NSToolbar alloc] initWithIdentifier: @"toolbar-shared"];
            [sibling setDelegate: delegate];
            [sibling setDisplayMode: NSToolbarDisplayModeLabelOnly];
            CHECK([kept displayMode] == NSToolbarDisplayModeLabelOnly, "the sibling's change reached the other toolbar");
            [kept setVisible: NO];
            [sibling release];
            [kept release];
        }
        CHECK(toolbarsFreed == 2, "the kept toolbar is freed once its owner lets go");

        if (failures == 0)
            puts("PASS: a toolbar and its window go away cleanly");
        return failures != 0;
    }
}
