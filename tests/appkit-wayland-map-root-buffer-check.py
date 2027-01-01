#!/usr/bin/env python3
# Licensed under the MIT license, the same as the rest of this project.
# Checks a WAYLAND_DEBUG=1 trace (stderr of tests/appkit-wayland-map-root-buffer.m) for darlinghq/darling#4474: the
# wl_surface of an xdg_toplevel must get a wl_surface.attach of a buffer while it is the one the toplevel was made
# for: after its get_xdg_surface, and before that object id is destroyed or released (ids are reused). Usage:
# appkit-wayland-map-root-buffer-check.py TRACE
import re
import sys

xdg = re.compile(r"-> xdg_wm_base#\d+\.get_xdg_surface\(new id xdg_surface#\d+, wl_surface#(\d+)\)")
attach = re.compile(r"-> wl_surface#(\d+)\.attach\(wl_buffer#\d+,")
destroy = re.compile(r"-> wl_surface#(\d+)\.destroy\(\)|wl_display#1\.delete_id\((\d+)\)")

live = {}  # surface id -> number of the trace line that made it a toplevel's root, and whether it got a buffer
results = []
for number, line in enumerate(open(sys.argv[1], errors="replace"), 1):
    made = xdg.search(line)
    if made:
        live[made.group(1)] = [number, False]
        continue
    got = attach.search(line)
    if got and got.group(1) in live:
        live[got.group(1)][1] = True
        continue
    gone = destroy.search(line)
    if gone:
        surface = gone.group(1) or gone.group(2)
        if surface in live:
            results.append((surface,) + tuple(live.pop(surface)))
results += [(surface,) + tuple(state) for surface, state in live.items()]
if not results:
    print("FAIL: no xdg_surface was made, so no window was created")
    sys.exit(1)
failed = False
for surface, number, buffered in results:
    print("%s wl_surface#%s (made at line %d): root surface %s a buffer" %
          ("PASS" if buffered else "FAIL", surface, number, "got" if buffered else "never got"))
    failed |= not buffered
sys.exit(1 if failed else 0)
