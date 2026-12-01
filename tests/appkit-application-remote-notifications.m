// Copyright (C) 2026 fr4nck
//
// NSApplication remote notification registration. The documentation lists registerForRemoteNotifications and
// isRegisteredForRemoteNotifications (macOS 10.14) and the older registerForRemoteNotificationTypes: and
// enabledRemoteNotificationTypes (10.7, deprecated in 10.14). Darling has no push service, so the test checks
// only that the selectors exist and that the calls an application makes at launch do not raise, and that an
// application that never registered is reported as not registered with no type enabled. It does not check what
// a registration does (nothing, GUESS).
// Build: clang -fobjc-arc -framework AppKit appkit-application-remote-notifications.m
// Not covered: delegate callbacks (application:didRegisterForRemoteNotificationsWithDeviceToken: and
// application:didFailToRegisterForRemoteNotificationsWithError:); no registration ever completes or fails here.
// On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC
// the first call raises an unrecognized selector.
#import <AppKit/AppKit.h>
#include <stdio.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

static int failures;
#define CHECK(c) do { if (!(c)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #c); failures++; } } while (0)

// An application subclass, as an application has: the launch code sends the message to its own NSApplication
// subclass instance.
@interface MyApplication : NSApplication
@end
@implementation MyApplication
@end

static NSApplication *app;

int main(void) {
    @autoreleasepool {
        CHECK([NSApplication instancesRespondToSelector:@selector(registerForRemoteNotifications)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(unregisterForRemoteNotifications)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(isRegisteredForRemoteNotifications)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(registerForRemoteNotificationTypes:)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(enabledRemoteNotificationTypes)]);

        // Not +sharedApplication: that connects to a window server. The methods read no state of the instance, so an
        // allocated one that is never initialized will do; it is kept to the end of the process, never deallocated.
        app = [MyApplication alloc];
        CHECK([app isKindOfClass:[MyApplication class]]);

        CHECK(![app isRegisteredForRemoteNotifications]);
        CHECK([app enabledRemoteNotificationTypes] == NSRemoteNotificationTypeNone);

        @try {
            [app registerForRemoteNotifications];
            [app registerForRemoteNotificationTypes:NSRemoteNotificationTypeBadge | NSRemoteNotificationTypeAlert];
            [app unregisterForRemoteNotifications];
            // GUESS: nothing completes without a push service, so the state is unchanged
            CHECK(![app isRegisteredForRemoteNotifications]);
            CHECK([app enabledRemoteNotificationTypes] == NSRemoteNotificationTypeNone);
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: raised %s\n", [[e name] UTF8String]);
            failures++;
        }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
