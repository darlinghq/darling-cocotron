Build `appkit-application-remote-notifications.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

The documentation lists `registerForRemoteNotifications` and `isRegisteredForRemoteNotifications` (macOS
10.14) and the older `registerForRemoteNotificationTypes:` and `enabledRemoteNotificationTypes` (10.7,
deprecated in 10.14) on `NSApplication`. Darling has no push service. The test checks that the five selectors
exist, that the calls an application makes at launch do not raise (the receiver is an allocated, never
initialized instance of an application subclass, so no window server is needed), and that an application that never registered is not registered and has
no type enabled.

GUESS (marked in the source and the test): a registration does nothing and the state stays "not registered, no
type enabled". Not covered: the delegate callbacks, because no registration completes or fails.

On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC
the first call raises an unrecognized-selector exception.
