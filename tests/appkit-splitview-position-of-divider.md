Build `appkit-splitview-position-of-divider.m` against the matching AppKit headers and framework; run it inside a Darling
prefix (`PASS` and exit 0 on success). It needs no window server.

`-[NSSplitView positionOfDividerAtIndex:]` is not in the public documentation or headers. DEVONthink 4 calls it on its own
split view subclass and on a plain NSSplitView, on its layout and window close paths; with the selector missing, the
exception aborts the close of the windows, so the application cannot quit. GUESS: the value is the leading edge of the
divider after the subview at the index (x for a vertical split view) and 0 for an index with no divider after it. The test
checks that on a plain split view and on a subclass of three subviews, and that the divider is where
`setPosition:ofDividerAtIndex:` put it. It does not check a horizontal split view or the value on macOS.

On master the selector does not exist: the first call raises an unrecognized-selector exception.
