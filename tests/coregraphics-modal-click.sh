#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of coregraphics-modal-click and appkit-modal-click on the headless sway named by $SWAYSOCK, $WAYLAND_DISPLAY and $XDG_RUNTIME_DIR, or,
# without SWAYSOCK, on the X server of $DISPLAY with a window manager: clicks the document window (640x480) where the modal
# window (300x150) is not, and checks on the screen that the modal window is still in front of it. Needs python3 with PIL,
# and swaymsg and grim, or xwininfo, xdotool and ImageMagick's import.
# The compositor must float the windows (sway: for_window [title=".*"] floating enable).
# Usage: coregraphics-modal-click.sh <command that runs coregraphics-modal-click or appkit-modal-click>
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (or DISPLAY, without it) in the command's environment.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2

# rect <n>: "x y width height" of the n-th toplevel by size, 0 the largest (the document window)
if [ -n "${SWAYSOCK:-}" ]; then
rect() { swaymsg -t get_tree | python3 -I -c '
import json, sys
found = []
def walk(n):
    if n.get("shell") == "xdg_shell":
        found.append(n["rect"])
    for c in n.get("nodes", []) + n.get("floating_nodes", []):
        walk(c)
walk(json.load(sys.stdin))
found.sort(key=lambda r: -r["width"] * r["height"])
i = int(sys.argv[1])
if i < len(found):
    r = found[i]
    print(r["x"], r["y"], r["width"], r["height"])' "$1"; }
shot() { grim -t png -; }
click() { swaymsg -q seat - cursor set "$1" "$2"; swaymsg -q seat - cursor press button1; sleep 0.2; swaymsg -q seat - cursor release button1; }
else
rect() { xwininfo -root -tree | python3 -I -c '
import re, subprocess, sys
found = []
for window in re.findall(r"^\s*(0x[0-9a-f]+) .* (?:640x480|300x150)\+", sys.stdin.read(), re.M):
    info = subprocess.run(["xwininfo", "-id", window], capture_output=True, text=True).stdout
    if "IsViewable" not in info:
        continue
    get = lambda name: int(re.search(name + r":\s+(-?\d+)", info).group(1))
    found.append((get("Absolute upper-left X"), get("Absolute upper-left Y"), get("Width"), get("Height")))
found = sorted(set(found), key=lambda r: -r[2] * r[3])
i = int(sys.argv[1])
if i < len(found):
    print(*found[i])' "$1"; }
shot() { import -window root png:-; }
click() { xdotool mousemove "$1" "$2"; sleep 0.2; xdotool mousedown 1; sleep 0.2; xdotool mouseup 1; }
fi
# the colour of the middle of the modal window: red while it is in front, blue when the document window covers it
middle() { read x y w h <<< "$(rect 1)"; shot | python3 -I -c '
import io, sys
from PIL import Image
r, g, b = Image.open(io.BytesIO(sys.stdin.buffer.read())).convert("RGB").getpixel((int(sys.argv[1]), int(sys.argv[2])))
print("red" if r > 200 and b < 60 else "blue" if b > 200 and r < 60 else "other %d %d %d" % (r, g, b))' $((x + w / 2)) $((y + h / 2)); }

status=0
check() { got=$(middle); if [ "$got" = red ]; then echo "PASS: $1"; else echo "FAIL: $1 (the middle of the modal window is $got)"; status=1; fi; }
read dx dy dw dh <<< "$(rect 0)"
[ -n "${dx:-}" ] || { echo "FAIL: the document window is not shown"; exit 1; }
check "the modal window is in front when it is shown"
for n in 1 2; do
    click $((dx + 10)) $((dy + 10))
    sleep 1.5
    check "the modal window is in front after click $n on the document window"
done
kill $pid 2>/dev/null; wait $pid 2>/dev/null
echo "RESULT failures=$status"
exit $status
