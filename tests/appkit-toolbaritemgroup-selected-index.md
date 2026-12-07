Build `appkit-toolbaritemgroup-selected-index.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

The header declares `selectedIndex` (macOS 10.15) as the most recently selected item of the group, or -1 if nothing
is selected. What the rest of the contract is was observed on macOS 26.7.3 (`QUIRK:` in the source): a group made by
a factory starts at -1, stores an index inside its subitems, ignores a negative one and raises `NSRangeException` for
one past the subitems; a group made with `initWithItemIdentifier:` ignores the setter whatever its subitems are; a
copy starts at -1. The test checks all of that, an application subclass whose setter wraps the superclass one (the
failing receiver in a real application was a subclass), the value and the group's other state (`selectionMode`,
`controlRepresentation`, `label`) not overwriting one another, two groups not sharing the value, and
`respondsToSelector:` for both accessors.

On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC
the first call raises an unrecognized-selector exception. The effect on the group's segmented control (the selected segment) is tested in appkit-toolbaritemgroup-segments.
