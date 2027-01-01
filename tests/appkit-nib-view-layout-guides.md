# Nib view layout guides

`appkit-nib-view-layout-guides.py DIR` writes `DIR/GuideView.nib` (with `nibfixture.py`): a 200x100 view that
archives a layout guide under `NSViewLayoutGuides` (its identifier `GuideIdentifier` under `NSLayoutGuideIdentifier`),
a 10x10 subview, and constraints that place the guide at x 20, width 40, full height, and centre the subview on it.
Build `appkit-nib-view-layout-guides.m` as a standalone Objective-C executable linked with AppKit and Foundation using
the Darling SDK, and run `appkit-nib-view-layout-guides DIR` in a Darling guest (`tests/fixtures/nib-view-layout-guides` holds the nib the script writes). It needs
no display connection.

The expected result is `nib view layout guides checks=8 failures=0`. The pre-fix library ignores
`NSViewLayoutGuides`, so the guide has no owning view and the layout raises "Layout item is outside the view tree", and
it reads the guide identifier from another key. Both keys are those macOS 26.1 writes when it archives a view with a
layout guide.
