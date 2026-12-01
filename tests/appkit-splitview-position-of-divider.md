Build `appkit-splitview-position-of-divider.m` against the matching AppKit headers and framework; run it inside a Darling
prefix (`PASS` and exit 0 on success). It needs no window server.

`-[NSSplitView positionOfDividerAtIndex:]` is not in the public documentation or headers but exists on Mac OS X 10.14.4 and macOS 26.7.3, and applications call it on their split views; with the selector missing the exception aborts them. The value (observed on both Macs) is the leading edge of the
divider after the subview at the index (x for a vertical split view, y otherwise) and -1 for an index with no divider after it (negative, the last subview or beyond). The test
checks that on a plain split view and on a subclass of three subviews, and that the divider is where
`setPosition:ofDividerAtIndex:` put it. It also checks a horizontal split view.

On master the selector does not exist: the first call raises an unrecognized-selector exception.
