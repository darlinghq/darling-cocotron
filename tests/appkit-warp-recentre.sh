#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-warp-recentre: moves the pointer when the program says STEP n.
#   appkit-warp-recentre.sh x11 <command that runs appkit-warp-recentre>
#     $DISPLAY is an X server with a window manager (Xvfb with xfwm4); needs xdotool.
#   appkit-warp-recentre.sh wayland <command that runs appkit-warp-recentre>
#     $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK name a headless sway whose windows float;
#     $VIRTUAL_POINTER is the built tests/wayland-virtual-pointer.c. Needs swaymsg and python3.
set -u
mode=$1
shift
work=$(mktemp -d)
out=$work/out vpout=$work/pointer
: > "$out"
if [ "$mode" = wayland ]; then
    mkfifo "$work/fifo"
    "${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}" < "$work/fifo" > "$vpout" 2>&1 &
    vp=$!
    exec 3> "$work/fifo"
else
    vp=
fi
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'exec 3>&-; kill $pid $vp 2>/dev/null; rm -rf "$work"' EXIT

waitfor() { for _ in $(seq 600); do grep -q "^$1\$" "$out" && return 0; sleep 0.1; done; echo "FAIL: no $1"; cat "$out"; exit 1; }
rel() { # dx dy
    if [ "$mode" = wayland ]; then echo "rel $1 $2" >&3; else xdotool mousemove_relative -- "$1" "$2"; fi
}
waitfor READY
if [ "$mode" = wayland ]; then
    sleep 0.3
    if [ "${CAPTURE:-}" = 1 ]; then
        center="960 540"
    else
    swaymsg -q '[title="warp-recentre"] move position 200 200, focus'
    sleep 0.3
    center=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "warp-recentre" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"] + r["width"] // 2, r["y"] + r["height"] // 2)
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))')
    fi
    [ -n "$center" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
    echo "abs ${center% *} ${center#* }" >&3
    sleep 0.3
    rel 3 3
else
    sleep 0.5
    if [ "${CAPTURE:-}" = 1 ]; then
        xdotool mousemove 900 500
    else
    win=$(xdotool search --name '^warp-recentre$' | head -1)
    [ -n "$win" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
    xdotool windowactivate "$win" mousemove --window "$win" 100 100
    fi
fi
waitfor 'STEP 1'
sleep 0.3
rel 10 5
waitfor 'STEP 2'
sleep 0.3
for _ in $(seq 20); do rel 10 0; sleep 0.1; done
waitfor 'STEP 3'
rel 10 0
for _ in $(seq 300); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
grep -v -E '^\[|wl_' "$out"
exit $status
