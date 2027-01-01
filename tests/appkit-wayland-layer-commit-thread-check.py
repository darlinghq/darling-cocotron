#!/usr/bin/env python3
# Licensed under the MIT license, the same as the rest of this project.
# Checks a WAYLAND_DEBUG=1 trace (stderr of tests/appkit-wayland-layer-commit-thread.m). A frame of the window attaches a
# buffer, asks for a frame callback and commits. A commit between the first two is one of the other thread, in the middle of
# the frame. Usage: appkit-wayland-layer-commit-thread-check.py TRACE
import re
import sys

subsurface = re.compile(r"get_subsurface\(new id wl_subsurface#\d+, wl_surface#\d+, wl_surface#(\d+)\)")
request = re.compile(r"-> wl_surface#(\d+)\.(attach|frame|commit)\((nil|)")

parents, attached = set(), {}
frames = commits = wrong = 0
for line in open(sys.argv[1], errors="replace"):
    made = subsurface.search(line)
    if made:
        parents.add(made.group(1))
    found = request.search(line)
    if not found:
        continue
    surface, name, nothing = found.groups()
    if name == "attach":
        attached[surface] = not nothing
        frames += surface in parents and not nothing
    elif name == "frame":
        attached[surface] = False
    else:
        commits += surface in parents
        wrong += surface in parents and attached.get(surface, False)
        attached[surface] = False
others = commits - frames  # each frame has one
print("%d frames of the window, %d other commits, %d of them in the middle of a frame" % (frames, others, wrong))
if frames < 100 or others < 100:
    print("FAIL: too few of them to tell (or the layer has no surface of its own)")
    sys.exit(1)
print("FAIL" if wrong else "PASS")
sys.exit(1 if wrong else 0)
