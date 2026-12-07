Build `appkit-toolbaritemgroup-segments.m` against the matching AppKit headers and framework (no ARC); run it
inside a Darling prefix with a display (`ALL PASSED` and exit 0 on success). It shows a real toolbar in a window.

A group made by `+groupWithItemIdentifier:images:selectionMode:labels:target:action:` is shown by the toolbar as one
segmented control (a segment per subitem, its image or else its label; the selection mode is the tracking mode; a click
sets `selectedIndex` and sends the group's action to its target from the group). The test reaches the control through
the view the toolbar installs for the item.

Observed on macOS 26.1 (probe p39, section C, a factory group): `-view` is nil and does not respond to `image`, `tag`
or `isEnabled`; initially image nil, tag -1, enabled; after `setEnabled:NO`, `setTag:7`, `setImage:` the group has an
image, tag -1 and is disabled, and a subitem is still enabled; `setSubitems:` keeps the nil view and the disabled
state; a copy has the nil view too, is enabled again, has tag -1 and keeps an image. Each line has a row.

Not observed, so not tested against macOS: how the group is drawn, the click path (the rows use the control as the
documentation describes a segmented control), validation of a group, a click in select-any and momentary mode, and
the tag and enabled rules of a plain group or item (the test only checks that a plain group keeps its tag).
