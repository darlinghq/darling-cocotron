#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Checks that a window the compositor tiled keeps the size the compositor gave it when the application sets
# another one (tests/appkit-wayland-tiled-app-size.m), on a headless sway compositor (swaymsg). Usage:
#   appkit-wayland-tiled-app-size.sh [--mode fixed|insist|settle] <directory> <command that runs "appkit-wayland-tiled-app-size <directory>">
# Without a mode the window is resizable and sets another size once: the tiled size stays. The modes, as in the
# program: fixed (a window that cannot be resized keeps the size its application sets), insist (an application
# that sets its size on every resize does not keep the window resizing), settle (an application that sets
# another size and the old one again gets two resize notifications, not a third for the old size).
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment (the directory must be
# visible to the guest). Needs swaymsg, python3 and SWAYSOCK.
set -u
mode=
if [ "${1:-}" = --mode ]; then mode=$2; shift 2; fi
dir=$1; shift
[ -z "$mode" ] || echo "$mode" > "$dir/mode"
out=$(mktemp)
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'touch "$dir/done"; kill $pid 2>/dev/null; rm -f "$out"' EXIT
for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
size() { # width and height of the window in sway's view
    swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "tile-win" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["width"], r["height"])
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))'
}
frame() { grep '^frame ' "$out" | tail -1 | cut -d' ' -f2-; }
for _ in $(seq 600); do [ -n "$(size)" ] && [ -n "$(frame)" ] && break; sleep 0.1; done
swaymsg -q '[title="tile-win"] floating disable'; sleep 2
tiled=$(size)
status=0
resizes_after_step() { awk '/^STEP/ { seen = 1; next } seen && /^resize/ { n++ } END { print n + 0 }' "$out"; }
if [ "$mode" != fixed ]; then
    if [ "$tiled" = "$(frame)" ]; then echo "PASS: tiled: $tiled"; else echo "FAIL: tiled: sway $tiled, frame $(frame)"; status=1; fi
fi
touch "$dir/go"
for _ in $(seq 600); do grep -q "^STEP" "$out" && break; sleep 0.1; done
sleep 4
case "$mode" in
fixed)
    if [ "$(frame)" = "900 700" ]; then echo "PASS: a window that cannot be resized keeps the size its application set: $(frame)"
    else echo "FAIL: a window that cannot be resized: frame $(frame), expected 900 700 (sway $(size))"; status=1; fi ;;
insist)
    n=$(resizes_after_step)
    if [ "$n" -lt 10 ]; then echo "PASS: an application that sets its size on every resize: $n resizes after the first"
    else echo "FAIL: an application that sets its size on every resize keeps the window resizing: $n resizes in 4 seconds"; status=1; fi ;;
settle)
    n=$(resizes_after_step)
    if [ "$n" = 0 ] && [ "$(frame)" = "$tiled" ]; then echo "PASS: the window's size was not reported again: frame $(frame)"
    else echo "FAIL: after setting 900x700 and the old size again: $n more resizes after STEP, frame $(frame), expected $tiled and 0"; status=1; fi ;;
*)
    if [ "$(size)" = "$tiled" ] && [ "$(frame)" = "$tiled" ]; then echo "PASS: the application's size does not replace the tiled size: $tiled"
    else echo "FAIL: after the application set 900x700: sway $(size), frame $(frame), expected $tiled"; status=1; fi ;;
esac
[ $status = 0 ] || { echo "--- test output:"; grep -v "^frame " "$out"; }
exit $status
