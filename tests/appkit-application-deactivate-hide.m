// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <stdio.h>

@interface NSWindow (TestActivation)
- (void) platformWindowActivated: (id) window displayIfNeeded: (BOOL) displayIfNeeded;
@end

static int failures;

static void expect(BOOL passed, const char *description)
{
    if (!passed) {
        fprintf(stderr, "FAIL: %s\n", description);
        failures++;
    } else {
        printf("PASS: %s\n", description);
    }
}

int main(void)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];

        __block NSInteger willResignCount = 0;
        __block NSInteger didResignCount = 0;
        __block BOOL activeDuringWillResign = NO;
        __block BOOL activeDuringDidResign = YES;
        __block NSInteger willUnhideCount = 0;
        __block NSInteger didUnhideCount = 0;
        __block NSInteger winResignKeyCount = 0;
        __block NSInteger winResignMainCount = 0;

        id obsWillResign = [nc addObserverForName:NSApplicationWillResignActiveNotification
                                           object:app
                                            queue:nil
                                       usingBlock:^(NSNotification *note) {
                                           willResignCount++;
                                           activeDuringWillResign = [app isActive];
                                       }];
        id obsDidResign = [nc addObserverForName:NSApplicationDidResignActiveNotification
                                          object:app
                                           queue:nil
                                      usingBlock:^(NSNotification *note) {
                                          didResignCount++;
                                          activeDuringDidResign = [app isActive];
                                      }];
        id obsWillUnhide = [nc addObserverForName:NSApplicationWillUnhideNotification
                                           object:app
                                            queue:nil
                                       usingBlock:^(NSNotification *note) {
                                           willUnhideCount++;
                                       }];
        id obsDidUnhide = [nc addObserverForName:NSApplicationDidUnhideNotification
                                          object:app
                                           queue:nil
                                      usingBlock:^(NSNotification *note) {
                                          didUnhideCount++;
                                      }];

        // 1. Activate then deactivate (windowless)
        [app activateIgnoringOtherApps:YES];
        expect([app isActive], "application becomes active after activateIgnoringOtherApps:YES");

        [app deactivate];
        expect(![app isActive], "deactivate makes application inactive");
        expect(willResignCount == 1 && didResignCount == 1,
               "deactivate posts WillResignActive and DidResignActive once");
        expect(activeDuringWillResign && !activeDuringDidResign,
               "isActive is YES during WillResignActive and NO during DidResignActive");

        // 2. Deactivating an already inactive application is a no-op
        [app deactivate];
        expect(![app isActive] && willResignCount == 1 && didResignCount == 1,
               "second deactivate while inactive posts no extra notifications");

        // 3. Deactivate with an active key+main window clears window _isActive, keyWindow, and mainWindow
        NSWindow *win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 120)
                                                    styleMask:NSWindowStyleMaskTitled
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        [win setReleasedWhenClosed:NO];
        id obsWinKey = [nc addObserverForName:NSWindowDidResignKeyNotification
                                       object:win
                                        queue:nil
                                   usingBlock:^(NSNotification *note) {
                                       winResignKeyCount++;
                                   }];
        id obsWinMain = [nc addObserverForName:NSWindowDidResignMainNotification
                                        object:win
                                         queue:nil
                                    usingBlock:^(NSNotification *note) {
                                        winResignMainCount++;
                                    }];

        [win platformWindowActivated:nil displayIfNeeded:NO];
        [win makeKeyAndOrderFront:nil];
        [win makeMainWindow];
        expect([app isActive] && [app keyWindow] == win && [app mainWindow] == win,
               "window is active key and main before deactivate");

        activeDuringWillResign = NO;
        activeDuringDidResign = YES;
        [app deactivate];
        expect(![app isActive], "deactivate with active window makes application inactive");
        expect(activeDuringWillResign && !activeDuringDidResign,
               "isActive is YES during WillResignActive and NO during DidResignActive even when a window was active");
        expect([app keyWindow] == nil && [app mainWindow] == nil,
               "deactivate clears keyWindow and mainWindow");
        expect(winResignKeyCount == 1 && winResignMainCount == 1,
               "deactivate posts NSWindowDidResignKeyNotification and NSWindowDidResignMainNotification");
        expect(willResignCount == 2 && didResignCount == 2,
               "deactivate with active window posts app resign notifications once");

        // Second deactivate after window-bearing deactivate is a no-op
        [app deactivate];
        expect(![app isActive] && willResignCount == 2 && didResignCount == 2,
               "second deactivate after window-bearing deactivate is a no-op");

        [nc removeObserver:obsWinKey];
        [nc removeObserver:obsWinMain];
        [win close];
        [win release];

        // 4. hideOtherApplications: does not hide self
        expect(![app isHidden], "application starts unhidden");
        [app hideOtherApplications:nil];
        expect(![app isHidden], "hideOtherApplications: does not hide self");
        [[NSWorkspace sharedWorkspace] hideOtherApplications];
        expect(![app isHidden], "NSWorkspace hideOtherApplications does not hide self");

        // 5. unhideAllApplications: unhides self without activating
        [app hide:nil];
        expect([app isHidden], "hide: hides the application");
        [app unhideAllApplications:nil];
        expect(![app isHidden], "unhideAllApplications: unhides self");
        expect(![app isActive], "unhideAllApplications: does not activate an inactive app");
        expect(willUnhideCount == 1 && didUnhideCount == 1,
               "unhideAllApplications: posts WillUnhide and DidUnhide once");

        // 6. unhideAllApplications: when already unhidden posts no extra unhide notifications
        [app unhideAllApplications:nil];
        expect(willUnhideCount == 1 && didUnhideCount == 1,
               "unhideAllApplications: while visible posts no extra notifications");

        [nc removeObserver:obsWillResign];
        [nc removeObserver:obsDidResign];
        [nc removeObserver:obsWillUnhide];
        [nc removeObserver:obsDidUnhide];
    }

    if (failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    return 1;
}
