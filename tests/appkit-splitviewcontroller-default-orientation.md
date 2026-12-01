Build `appkit-splitviewcontroller-default-orientation.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

The split view an `NSSplitViewController` makes for itself lays its items out side by side (vertical dividers). DEVONthink 4
builds its main window in code from a controller made with `-init`; with a horizontal split view its sidebar, content and
inspector panes were stacked, each as wide as the window, and the list pane was drawn black. GUESS: the default is vertical.
The test checks that and that two items added to a fresh controller end up side by side with the height of the split view. It
does not check a split view the application sets or one decoded from a nib (the nib decides there).

On master the first check fails and the items are stacked.
