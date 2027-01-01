Build `appkit-toolbar-item-menu-indicator.m` against the matching AppKit headers and framework (no ARC); run it
inside a Darling prefix (`PASS` lines and exit 0 on success). It needs a display (X11 or Wayland).

`-[NSToolbarItem setMenuIndicatorShown:forSegment:]` is private and its behaviour on macOS was not observed. The
test checks our choice: it sets the menu indicator of the item's segmented control (its view, or the control of a
factory group) and does nothing for other items and for segments out of range.
