Build `appkit-application-remote-notifications.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

The documentation lists `registerForRemoteNotifications` and `isRegisteredForRemoteNotifications` (macOS
10.14), the older `registerForRemoteNotificationTypes:` and `enabledRemoteNotificationTypes` (10.7,
deprecated in 10.14) on `NSApplication`, and the delegate methods for a device token and for a failed registration.
Darling has no push service, so a registration fails as it does for an application without the push entitlement
on macOS. What that looks like was observed on macOS 26.7.3 and Mac OS X 10.14.4 (`QUIRK:` in the source): the
application counts as registered at once (and stays so after the failure), the older form also keeps its types,
the delegate's `application:didFailToRegisterForRemoteNotificationsWithError:` is called on the main run loop
after the call (not inside it) with an `NSOSStatusErrorDomain` error of code 13, and unregistering clears the
registration and the types. The test checks the selectors, those states and the callback (receiver: an allocated,
never initialized instance of an application subclass, so no window server is needed), and that a delegate
without the method is not messaged. Not covered: the device token callback, which never happens.

On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC
the first call raises an unrecognized-selector exception.
