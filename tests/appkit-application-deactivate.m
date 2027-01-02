// NSApplication -deactivate transitions an active application to inactive, posts
// WillResignActive and DidResignActive notifications in order, resigns key/main
// windows, hides hidesOnDeactivate windows, guards re-entrancy, and is a no-op
// when already inactive.
// CFLAGS: -fno-objc-arc -framework Foundation -framework AppKit
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL %d: %s\n", __LINE__, msg); failures++; } } while (0)

@interface NSWindow (DeactivateTest)
- (BOOL) _isHiddenForDeactivation;
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        NSMutableArray *events = [NSMutableArray array];
        __block BOOL didReenter = NO;

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        id obsWill = [nc addObserverForName: NSApplicationWillResignActiveNotification
                                     object: app
                                      queue: nil
                                 usingBlock: ^(NSNotification *n) {
                                     (void) n;
                                     [events addObject: [NSString stringWithFormat: @"will:%d", (int) [app isActive]]];
                                     if (!didReenter) {
                                         didReenter = YES;
                                         [app deactivate];
                                     }
                                 }];
        id obsDid = [nc addObserverForName: NSApplicationDidResignActiveNotification
                                    object: app
                                     queue: nil
                                usingBlock: ^(NSNotification *n) {
                                    (void) n;
                                    [events addObject: [NSString stringWithFormat: @"did:%d", (int) [app isActive]]];
                                }];
        id obsKey = [nc addObserverForName: NSWindowDidResignKeyNotification
                                    object: nil
                                     queue: nil
                                usingBlock: ^(NSNotification *n) {
                                    (void) n;
                                    [events addObject: @"resignKey"];
                                }];
        id obsMain = [nc addObserverForName: NSWindowDidResignMainNotification
                                     object: nil
                                      queue: nil
                                 usingBlock: ^(NSNotification *n) {
                                     (void) n;
                                     [events addObject: @"resignMain"];
                                 }];

        // Deactivating while already inactive is a no-op
        if (![app isActive]) {
            [app deactivate];
            CHECK([events count] == 0, "deactivate while inactive posts no notifications");
        }

        NSWindow *win = [[[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 150)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        [win setReleasedWhenClosed: NO];

        NSPanel *panel = [[[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 120, 80)
                                                     styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered
                                                         defer: NO] autorelease];
        [panel setReleasedWhenClosed: NO];
        [panel setHidesOnDeactivate: YES];

        [app activateIgnoringOtherApps: YES];
        [panel orderFront: nil];
        [win makeKeyAndOrderFront: nil];
        [win makeMainWindow];
        [events removeAllObjects];
        didReenter = NO;

        CHECK([app isActive] == YES, "app is active before deactivate");
        CHECK([app keyWindow] == win, "win is key before deactivate");
        CHECK([app mainWindow] == win, "win is main before deactivate");
        CHECK([panel _isHiddenForDeactivation] == NO, "panel not hidden before deactivate");

        [app deactivate];

        CHECK([app isActive] == NO, "app is inactive after deactivate");
        CHECK([app keyWindow] == nil, "keyWindow is nil after deactivate");
        CHECK([app mainWindow] == nil, "mainWindow is nil after deactivate");
        CHECK([panel _isHiddenForDeactivation] == YES, "hidesOnDeactivate panel hidden on deactivate");
        CHECK(didReenter == YES, "re-entrant deactivate inside WillResignActive ran and was guarded");
        CHECK([events count] == 4, "4 notifications posted on deactivate (no duplicates from re-entrancy)");
        if ([events count] == 4) {
            CHECK([events[0] isEqualToString: @"will:1"], "WillResignActive posted first while active");
            CHECK([events[1] isEqualToString: @"resignKey"], "resignKey posted after WillResignActive");
            CHECK([events[2] isEqualToString: @"resignMain"], "resignMain posted after resignKey");
            CHECK([events[3] isEqualToString: @"did:0"], "DidResignActive posted last while inactive");
        }

        // Calling deactivate again while inactive posts nothing
        [events removeAllObjects];
        [app deactivate];
        CHECK([events count] == 0, "second deactivate is a no-op");

        [nc removeObserver: obsWill];
        [nc removeObserver: obsDid];
        [nc removeObserver: obsKey];
        [nc removeObserver: obsMain];
        [panel close];
        [win close];
    }
    printf(failures ? "FAIL appkit-application-deactivate\n" : "PASS appkit-application-deactivate\n");
    return failures != 0;
}
