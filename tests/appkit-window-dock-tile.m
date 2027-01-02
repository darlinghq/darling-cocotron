// NSWindow -dockTile lazily creates an NSDockTile owned by the window, returns the
// same instance on repeated calls, does not create a retain cycle, and clears owner
// when the window deallocates.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit -framework CoreGraphics -framework CoreFoundation
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static int deallocCount;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

// The application looks for released windows at the start of an event pass, before
// the delayed updates of a window, which retain it, have run: one pass is not enough.
static void drainReleasedWindows(void) {
    for (int pass = 0; pass < 10; pass++) {
        @autoreleasepool {
            [NSApp nextEventMatchingMask: NSEventMaskAny
                               untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                  inMode: NSDefaultRunLoopMode
                                 dequeue: NO];
        }
    }
}

@interface TrackedWindow : NSWindow
@end

@implementation TrackedWindow
- (void) dealloc {
    deallocCount++;
    [super dealloc];
}
@end

int main(void) {
    NSDockTile *retainedTile = nil;
    @autoreleasepool {
        [NSApplication sharedApplication];

        TrackedWindow *win = [[TrackedWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 150)
                                                              styleMask: NSWindowStyleMaskTitled
                                                                backing: NSBackingStoreBuffered
                                                                  defer: YES];
        [win setReleasedWhenClosed: NO];

        NSDockTile *tile1 = [win dockTile];
        NSDockTile *tile2 = [win dockTile];
        CHECK(tile1 != nil, "dockTile returns non-nil NSDockTile");
        CHECK([tile1 isKindOfClass: [NSDockTile class]], "dockTile is an NSDockTile");
        CHECK(tile1 == tile2, "repeated dockTile calls return same instance");
        CHECK([tile1 owner] == win, "dockTile owner is the window");

        [tile1 setBadgeLabel: @"42"];
        [tile1 setShowsApplicationBadge: YES];
        CHECK([[tile1 badgeLabel] isEqualToString: @"42"], "badgeLabel round-trips");
        CHECK([tile1 showsApplicationBadge] == YES, "showsApplicationBadge round-trips");

        retainedTile = [tile1 retain];
        [win close];
        [win release];
    }
    drainReleasedWindows();
    CHECK(deallocCount == 1, "window deallocates without retain cycle from dockTile");
    CHECK([retainedTile owner] == nil, "dockTile owner cleared to nil on window dealloc");
    [retainedTile release];

    printf(failures ? "FAIL appkit-window-dock-tile\n" : "PASS appkit-window-dock-tile\n");
    return failures != 0;
}
