// Copyright (C) 2026 fr4nck
//
// NSApplication remote notification registration. The documentation lists registerForRemoteNotifications and
// isRegisteredForRemoteNotifications (macOS 10.14), the older registerForRemoteNotificationTypes: and
// enabledRemoteNotificationTypes (10.7, deprecated in 10.14), and the delegate methods
// application:didRegisterForRemoteNotificationsWithDeviceToken: and
// application:didFailToRegisterForRemoteNotificationsWithError:. Darling has no push service, so a registration
// fails. What it does is a QUIRK of the original, observed on macOS 26.7.3 and Mac OS X 10.14.4 for an application
// without the push entitlement (tier 2; probes in vd-upstream/mac-probes/cr1201c/probe1.m and probe4.m): the
// application counts as registered at once, the older form also keeps its types, the delegate gets the failure
// callback on the main run loop after the call (not inside it) with an NSOSStatusErrorDomain error of code 13, and
// unregistering clears both.
// Build: clang -fobjc-arc -framework AppKit appkit-application-remote-notifications.m
// Not covered: the device token callback, which never happens here.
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

// The instance variables are declared and synthesized by hand: the 32-bit Objective-C runtime has no automatic ones.
@interface Delegate : NSObject {
    int _failures;
    int _successes;
    NSString *_domain;
    NSInteger _code;
    BOOL _mainThread;
}
@property int failures;
@property int successes;
@property(copy) NSString *domain;
@property NSInteger code;
@property BOOL mainThread;
@end
@implementation Delegate
@synthesize failures = _failures, successes = _successes, domain = _domain, code = _code, mainThread = _mainThread;
- (void)application:(NSApplication *)application didFailToRegisterForRemoteNotificationsWithError:(NSError *)error {
    self.failures++;
    self.domain = [error domain];
    self.code = [error code];
    self.mainThread = [NSThread isMainThread];
}
- (void)application:(NSApplication *)application didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)token {
    self.successes++;
}
@end

static void spin(void) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
}

static NSApplication *app;

int main(void) {
    @autoreleasepool {
        CHECK([NSApplication instancesRespondToSelector:@selector(registerForRemoteNotifications)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(unregisterForRemoteNotifications)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(isRegisteredForRemoteNotifications)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(registerForRemoteNotificationTypes:)]);
        CHECK([NSApplication instancesRespondToSelector:@selector(enabledRemoteNotificationTypes)]);

        // Not +sharedApplication: that connects to a window server. The methods use no other state of the instance,
        // so an allocated one that is never initialized will do; it is kept to the end of the process.
        app = [MyApplication alloc];
        CHECK([app isKindOfClass:[MyApplication class]]);
        Delegate *delegate = [Delegate new];
        [app setDelegate:(id)delegate];

        CHECK(![app isRegisteredForRemoteNotifications]);
        CHECK([app enabledRemoteNotificationTypes] == NSRemoteNotificationTypeNone);

        @try {
            [app registerForRemoteNotifications];
            CHECK([app isRegisteredForRemoteNotifications]);
            CHECK([app enabledRemoteNotificationTypes] == NSRemoteNotificationTypeNone);
            CHECK(delegate.failures == 0);   // reported later, not inside the call
            spin();
            CHECK(delegate.failures == 1);
            CHECK([delegate.domain isEqualToString:NSOSStatusErrorDomain]);
            CHECK(delegate.code == 13);
            CHECK(delegate.mainThread);
            CHECK(delegate.successes == 0);
            CHECK([app isRegisteredForRemoteNotifications]);   // stays marked after the failure

            [app registerForRemoteNotificationTypes:NSRemoteNotificationTypeBadge | NSRemoteNotificationTypeAlert];
            CHECK([app isRegisteredForRemoteNotifications]);
            CHECK([app enabledRemoteNotificationTypes] == (NSRemoteNotificationTypeBadge | NSRemoteNotificationTypeAlert));
            spin();
            CHECK(delegate.failures == 2);

            [app unregisterForRemoteNotifications];
            CHECK(![app isRegisteredForRemoteNotifications]);
            CHECK([app enabledRemoteNotificationTypes] == NSRemoteNotificationTypeNone);
            spin();
            CHECK(delegate.failures == 2);   // unregistering reports nothing

            // a delegate without the method is not messaged
            [app setDelegate:(id)[NSObject new]];
            [app registerForRemoteNotifications];
            spin();
            CHECK(delegate.failures == 2);
            [app setDelegate:nil];
            [app registerForRemoteNotifications];
            spin();
        } @catch (NSException *e) {
            fprintf(stderr, "FAIL: raised %s: %s\n", [[e name] UTF8String], [[e reason] UTF8String]);
            failures++;
        }
    }
    if (failures) return 1;
    printf("PASS\n");
    return 0;
}
