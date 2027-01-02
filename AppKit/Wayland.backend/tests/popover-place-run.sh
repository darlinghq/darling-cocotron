#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2027 Lubos Dolezel
#
# Checks on a headless sway compositor, in what it shows (grim), that a popover is next to the view it is shown from
# wherever the compositor put the window. Usage:
#   popover-place-run.sh floating|tiled <command that runs popover-place>
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment. Needs swaymsg, grim, python3,
# and SWAYSOCK and WAYLAND_DISPLAY for the compositor, whose output has scale 1. Prints PASS/FAIL lines.
# "floating": the window is moved before the popover is shown, and once more while it is. "tiled": sway lays it out.
set -u
layout=$1
shift
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
failed=0
await() {
    for _ in $(seq "$2"); do
        grep -q "^$1" "$out" && return
        sleep 0.1
    done
    echo "FAIL: no \"$1\""; cat "$out"; exit 1
}
window='[title="^Popover place fixture$"]'
# check <label> <below|right>: the green popover touches the blue view at that edge and is centred on it.
check() {
    grim -t ppm "$work/shot.ppm" && python3 -I - "$work/shot.ppm" "$@" <<'PY' || failed=1
import sys
data = open(sys.argv[1], "rb").read()
label, edge = sys.argv[2:4]
fields = data.split(None, 4)
width, height = int(fields[1]), int(fields[2])
pixels = data[-3 * width * height:]
def box(wanted):
    xs, ys = [], []
    for y in range(height):
        row = pixels[3 * width * y:3 * width * (y + 1)]
        at = [x for x in range(width) if all(abs(row[3 * x + i] - wanted[i]) < 40 for i in range(3))]
        if len(at) >= 10:
            ys.append(y)
            xs += [at[0], at[-1]]
    return (min(xs), min(ys), max(xs) + 1, max(ys) + 1) if xs else None
view, popover = box((0, 0, 255)), box((0, 255, 0))
ok = view is not None and popover is not None
if ok and edge == "below":
    ok = abs(popover[1] - view[3]) <= 1 and abs(popover[0] + popover[2] - view[0] - view[2]) <= 2
elif ok:
    ok = abs(popover[0] - view[2]) <= 1 and abs(popover[1] + popover[3] - view[1] - view[3]) <= 2
print("%s %s: view %s popover %s" % ("PASS" if ok else "FAIL", label, view, popover))
sys.exit(not ok)
PY
}
await READY 600
if [ "$layout" = tiled ]; then
    swaymsg "$window floating disable" > /dev/null
else
    swaymsg "$window floating enable, move position 500 250" > /dev/null
fi
await "SHOWN below" 200
check "$layout, below" below
if [ "$layout" = floating ]; then
    swaymsg "$window move position 150 380" > /dev/null
    sleep 1
    check "$layout, moved while shown" below
fi
await "SHOWN right" 200
check "$layout, at the right" right
await "SHOWN at once" 200
check "$layout, shown with its window" below
await DONE 200
grep -E "^(PASS|FAIL)" "$out"
grep -q "^FAIL" "$out" && failed=1
exit $failed
