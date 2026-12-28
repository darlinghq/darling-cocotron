#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Drives tooltip-popup.m on a headless sway compositor with a virtual pointer: clicks in window A, then moves to
# window B. Usage:
#   tooltip-popup-run.sh <command that runs tooltip-popup>
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment. Needs swaymsg, python3,
# SWAYSOCK and WAYLAND_DISPLAY for the compositor, and VIRTUAL_POINTER, the path of a built
# tests/wayland-virtual-pointer.c.
set -u
pointer=${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}
work=$(mktemp -d)
out=$work/out vpout=$work/pointer
mkfifo "$work/fifo"
"$pointer" < "$work/fifo" > "$vpout" 2>&1 &
vp=$!
exec 3> "$work/fifo"
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'exec 3>&-; kill $pid $vp 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do grep -q '^READY' "$vpout" && break; sleep 0.1; done
grep -q '^READY' "$vpout" || { echo "FAIL: no virtual pointer"; cat "$vpout"; exit 1; }
for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }

# The middle of the window with that title.
middle() {
    swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == sys.argv[1] and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"] + r["width"] // 2, r["y"] + r["height"] // 2)
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))' "Tool tip popup fixture $1"
}
for _ in $(seq 100); do [ -n "$(middle A)" ] && [ -n "$(middle B)" ] && break; sleep 0.1; done
# Side by side: a compositor may put one on top of the other.
swaymsg '[title="^Tool tip popup fixture A$"] floating enable, move position 100 100' > /dev/null
swaymsg '[title="^Tool tip popup fixture B$"] floating enable, move position 700 100' > /dev/null
sleep 2
a=$(middle A) b=$(middle B)
[ -n "$a" ] && [ -n "$b" ] || { echo "FAIL: no windows"; cat "$out"; exit 1; }

echo "$a" >&3
for _ in $(seq 200); do grep -q '^SC2-DONE' "$out" && break; sleep 0.1; done
echo "move $b" >&3
wait $pid
status=$?
cat "$out"
exit $status
