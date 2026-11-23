Build `appkit-toolbaritemgroup-selected-index.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

The documentation declares `selectedIndex` (macOS 10.15) as a read-write `NSInteger` property of
`NSToolbarItemGroup`, the index of the most recently selected subitem of a grouped toolbar item. It states no
default and nothing about an index outside the subitems, so the test does not check the default, an
out-of-range value or a copy. It checks, on a group made with `initWithItemIdentifier:`, one made by the
images factory and an instance of an application subclass whose setter wraps the superclass one (the failing
receiver in a real application was a subclass): set/get round trips, the value and the group's other state
(`selectionMode`, `controlRepresentation`, `label`, `subitems`) not overwriting one another, two groups not
sharing the value, and `respondsToSelector:` for both accessors.

On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC
the first call raises an unrecognized-selector exception. The value is only stored, so no effect on how the
group is displayed is tested.
