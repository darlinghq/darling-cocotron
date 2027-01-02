#!/usr/bin/env python3
"""usage: appkit-storyboard-creator.py OUTPUT_DIR  (writes Creator.storyboardc for appkit-storyboard-creator.m)"""
import os
import plistlib
import struct
import sys

from nibfixture import RESPONDER, write_nib

VIEW = ["NSViewController"] + RESPONDER


def custom(a, original, supers, **fields):
    return a.obj("NSClassSwapper", ["NSObject"], NSClassName=a.add("Fixture" + original[2:]),
                 NSOriginalClassName=a.add(original), **fields)


def scene(last, made, separate=False):
    def build(a, owner):
        other = custom(a, "NSViewController", VIEW, NSTitle=a.add("Other"))
        controller = made["controller"] = custom(a, "NSViewController", VIEW, NSTitle=a.add("Scene"))
        # Refers back to the controller while the controller is being decoded.
        child = a.obj("FixtureChild", ["NSObject"], Parent=controller)
        a.objects[controller.data]["Child"] = child
        holder = a.obj("FixtureHolder", ["NSObject"])
        action = a.obj("NSNibControlConnector", ["NSNibConnector", "NSObject"],
                       NSSource=holder, NSDestination=controller, NSLabel=a.add("poke:"))
        # Equal UIDs in separate objects, as an archive writer that does not share them stores them.
        marked = a.outlet(plistlib.UID(owner.data) if separate else owner, controller, "sceneController")
        rest = [a.outlet(holder, other, "other"), a.outlet(controller, holder, "representedObject"),
                a.outlet(holder, controller, "controller"), action]
        return [other, controller, holder], rest + [marked] if last else [marked] + rest
    return build


# Names are decoded before the connections: adds one for the controller.
def name_controller(path, controller):
    with open(path, "rb") as f:
        plist = plistlib.load(f)
    objects = plist["$objects"]
    data = objects[plist["$top"]["IB.objectdata"].data]
    for key, value in (("NSNamesKeys", controller), ("NSNamesValues", plistlib.UID(len(objects)))):
        objects[data[key].data]["NS.objects"].append(value)
    objects.append("Named")
    with open(path, "wb") as f:
        plistlib.dump(plist, f, fmt=plistlib.FMT_BINARY)


def window_scene(a, owner):  # no custom class
    controller = a.obj("NSWindowController", RESPONDER)
    return [controller], [a.outlet(owner, controller, "sceneController")]


def unmarked_scene(a, owner):
    return [custom(a, "NSViewController", VIEW)], []


# An AppKit controller class with its own -initWithCoder:, without a custom class.
def plain_scene(name):
    def build(a, owner):
        controller = a.obj(name, VIEW)
        return [controller], [a.outlet(owner, controller, "sceneController")]
    return build


# The XML form of a keyed archive, where every reference is a separate {CF$UID} dictionary.
def xml_uids(value):
    if isinstance(value, plistlib.UID):
        return {"CF$UID": value.data}
    if isinstance(value, dict):
        return {key: xml_uids(item) for key, item in value.items()}
    return [xml_uids(item) for item in value] if isinstance(value, list) else value


def write_xml(source, path):
    with open(source, "rb") as f:
        plist = plistlib.load(f)
    with open(path, "wb") as f:
        plistlib.dump(xml_uids(plist), f)


out = os.path.join(sys.argv[1], "Creator.storyboardc")
os.makedirs(out, exist_ok=True)
for name in ("Scene", "Last", "Named"):
    made = {}
    write_nib(os.path.join(out, name + ".nib"), scene(name != "Scene", made))
    if name == "Named":
        name_controller(os.path.join(out, name + ".nib"), made["controller"])
# A NIBArchive scene compiled by ibtool, and a copy with its two connections swapped so that the one
# from the controller comes before sceneController. Objects 6 and 14 are the connectors.
with open(os.path.join(os.path.dirname(__file__), "fixtures/storyboards/Single.storyboardc/Content.nib"), "rb") as f:
    archive = f.read()
first, second = (b"\x0a" + struct.pack("<I", index) for index in (6, 14))
i, j = archive.index(first), archive.index(second)
assert j - i == 6, "the fixture changed"
for name, data in (("Archive", archive), ("ArchiveLast", archive[:i] + second + archive[i + 5:j] + first + archive[j + 5:])):
    with open(os.path.join(out, name + ".nib"), "wb") as f:
        f.write(data)
write_nib(os.path.join(out, "Separate.nib"), scene(True, {}, True))
write_xml(os.path.join(out, "Last.nib"), os.path.join(out, "Xml.nib"))
for name in ("Split", "Tab"):
    write_nib(os.path.join(out, name + ".nib"), plain_scene("NS%sViewController" % name))
write_nib(os.path.join(out, "Window.nib"), window_scene)
write_nib(os.path.join(out, "Unmarked.nib"), unmarked_scene)
names = {n: n for n in ("Scene", "Last", "Named", "Separate", "Xml", "Split", "Tab", "Window", "Unmarked", "Archive", "ArchiveLast")}
with open(os.path.join(out, "Info.plist"), "wb") as f:
    plistlib.dump({"NSStoryboardDesignatedEntryPointIdentifier": "Scene", "NSViewControllerIdentifiersToNibNames": names}, f)
