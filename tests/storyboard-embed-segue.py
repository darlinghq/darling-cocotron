#!/usr/bin/env python3
"""Write EmbedFixture.storyboardc, a compiled storyboard for storyboard-embed-segue.m, into the given directory.

It copies the shape of a storyboard view controller with an embed segue: the scene nib holds the controller, the
segue template (NSContainerView nil, outlets controller and storyboard) and the controller's external-objects table
for view loading; the view nib connects the template's containerView outlet to a subview through the table's
UpstreamPlaceholder-2. The table lists the controller as NSNull, which the controller maps back to itself.
usage: storyboard-embed-segue.py OUTPUT_DIR"""
import os
import plistlib
import sys

from nibfixture import RESPONDER, write_nib

VIEW_CONTROLLER = ["NSViewController"] + RESPONDER


def placeholder(a, identifier):
    return a.obj("NSNibExternalObjectPlaceholder", ["NSObject"],
                 NSExternalObjectPlaceholderIdentifier=a.add(identifier))


def container_scene(a, owner):
    template = a.obj("NSStoryboardEmbedSegueTemplate", ["NSStoryboardSegueTemplate", "NSObject"],
                     NSTrigger=a.add("IBSegueTriggerViewDidLoad"), NSDestinationControllerIdentifier=a.add("Leaf"))
    table = a.obj("NSDictionary", ["NSObject"],
                  **{"NS.keys": [a.add("UpstreamPlaceholder-1"), a.add("UpstreamPlaceholder-2")],
                     "NS.objects": [a.obj("NSNull", ["NSObject"]), template]})
    controller = a.obj("NSViewController", VIEW_CONTROLLER, NSNibName=a.add("Container-view"),
                       NSStoryboardSegueTemplates=a.array([template]),
                       NSExternalObjectsTableForViewLoading=table)
    storyboard = placeholder(a, "NSStoryboardPlaceholder")
    return ([controller, storyboard],
            [a.outlet(owner, controller, "sceneController"),
             a.outlet(template, controller, "controller"), a.outlet(template, storyboard, "storyboard")])


def container_view(a, owner):
    container = a.view(120, 60)
    root = a.obj("NSView", RESPONDER, NSFrame=a.add("{{0, 0}, {200, 100}}"), NSSubviews=a.array([container]))
    upstream = placeholder(a, "UpstreamPlaceholder-2")
    return ([root, upstream], [a.outlet(owner, root, "view"), a.outlet(upstream, container, "containerView")])


def leaf_scene(a, owner):
    return [a.obj("NSViewController", VIEW_CONTROLLER, NSNibName=a.add("Leaf-view"))], []


def view_nib(width, height):
    def build(a, owner):
        view = a.view(width, height)
        return [view], [a.outlet(owner, view, "view")]
    return build


out = os.path.join(sys.argv[1], "EmbedFixture.storyboardc")
os.makedirs(out, exist_ok=True)
write_nib(os.path.join(out, "Container.nib"), container_scene)
write_nib(os.path.join(out, "Container-view.nib"), container_view)
write_nib(os.path.join(out, "Leaf.nib"), leaf_scene)
write_nib(os.path.join(out, "Leaf-view.nib"), view_nib(80, 40))
with open(os.path.join(out, "Info.plist"), "wb") as f:
    plistlib.dump({"NSStoryboardDesignatedEntryPointIdentifier": "Container",
                   "NSStoryboardVersion": 1,
                   "NSViewControllerIdentifiersToNibNames": {"Container": "Container", "Leaf": "Leaf"}}, f)
