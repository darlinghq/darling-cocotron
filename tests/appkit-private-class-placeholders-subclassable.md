Build `appkit-private-class-placeholders-subclassable.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

DEVONthink links `NSBrowserTableView`, `NSTokenTextView` and `NSTextViewCompletionWindow` as the superclasses of its own
classes, so without the three AppKit classes it does not load (`Symbol not found: _OBJC_CLASS_$_NSBrowserTableView`). The test
checks that the classes exist, sit under NSTableView, NSTextView and NSWindow, and that a subclass made by the application
works as an instance of its superclass (a table view with no rows, a text view that stores a string; a window class is only
checked for its superclass because creating a window needs a window server).

GUESS: the superclasses. They are not confirmed on a Mac; they follow what the names and their use suggest. Private API: the
placeholders have none of the macOS methods.

Before the change the classes do not exist, so the first checks fail and DEVONthink does not start.
