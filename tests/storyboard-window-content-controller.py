#!/usr/bin/env python3
"""Write WindowFixture.storyboardc, a compiled storyboard for storyboard-window-content-controller.m, into the given directory.

The Window scene is a window controller archived the way a storyboard window controller is: an IBWindowTemplate and an
IBWindowTemplateContentViewController, with no window outlet connection.
usage: storyboard-window-content-controller.py OUTPUT_DIR"""
import os
import plistlib
import sys

from nibfixture import RESPONDER, write_nib

VIEW_CONTROLLER = ["NSViewController"] + RESPONDER


def window_scene(a, owner):
    content = a.obj("NSViewController", VIEW_CONTROLLER, NSNibName=a.add("Content-view"))
    window = a.obj("NSWindowTemplate", ["NSObject"], NSWindowClass=a.add("FixtureWindow"), NSWTFlags=0,
                   NSWindowBacking=2, NSWindowStyleMask=15, NSWindowTitle=a.add("Fixture"),
                   NSWindowRect=a.add("{{100, 100}, {320, 200}}"), NSScreenRect=a.add("{{0, 0}, {1920, 1080}}"))
    controller = a.obj("FixtureWindowController", ["NSWindowController"] + RESPONDER, IBWindowTemplate=window,
                       IBWindowTemplateContentViewController=content)
    return [controller], []


def content_view(a, owner):
    view = a.view(240, 120)
    return [view], [a.outlet(owner, view, "view")]


out = os.path.join(sys.argv[1], "WindowFixture.storyboardc")
os.makedirs(out, exist_ok=True)
write_nib(os.path.join(out, "Window.nib"), window_scene)
write_nib(os.path.join(out, "Content-view.nib"), content_view)
with open(os.path.join(out, "Info.plist"), "wb") as f:
    plistlib.dump({"NSStoryboardDesignatedEntryPointIdentifier": "Window",
                   "NSStoryboardVersion": 1,
                   "NSViewControllerIdentifiersToNibNames": {"Window": "Window"}}, f)
