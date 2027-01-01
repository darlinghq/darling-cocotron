Build `appkit-toolbaritemgroup-titles.m` against the matching AppKit headers and
framework; run it inside a Darling prefix (`PASS` and exit 0 on success). Needs a
display (X11 or Wayland), because `-[NSSegmentedControl setLabel:forSegment:]`
initializes `NSColor`/`NSDisplay` in Cocotron.

Checks `+[NSToolbarItemGroup groupWithItemIdentifier:titles:selectionMode:labels:target:action:]`
(macOS 10.15 public AppKit API): subitem titles, nil images, optional labels/palette labels,
all three selection modes, mismatched label counts, empty titles array, independent subitems,
subclass receiver, `selectedIndex` bounds, and `-copy`.

Segment display in a live `NSToolbar` (showing `[subitem title]` on each segment) is
checked in `tests/appkit-toolbaritemgroup-segments.m`.

Undocumented edge-case details (UUID subitem identifiers, paletteLabel mirroring,
mismatched label counts, plain `NSToolbarItemGroup` return class) mirror the `images:`
factory measured on macOS 26.7.3 and have not yet been directly measured on macOS for the
`titles:` overload.
