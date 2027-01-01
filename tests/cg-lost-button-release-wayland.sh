#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Drives tests/cg-lost-button-release.m on a headless sway with a virtual pointer (the helper
# tests/wayland-virtual-pointer.c, in $VIRTUAL_POINTER, on a 1920x1080 extent). $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and
# $SWAYSOCK must name the compositor. Usage:
#   cg-lost-button-release-wayland.sh <command that runs cg-lost-button-release>
set -u
work=$(mktemp -d)
out=$work/out
mkfifo "$work/fifo"
"${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}" < "$work/fifo" > /dev/null &
vp=$!
exec 3> "$work/fifo"
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'exec 3>&-; kill $pid $vp 2>/dev/null; rm -rf "$work"' EXIT

waitfor() {
    for _ in $(seq 600); do grep -q "^$1" "$out" && return 0; sleep 0.1; done
    echo "FAIL: no $1"; cat "$out"; exit 1
}
waitfor READY
# the compositor places the window itself
read -r x y < <(swaymsg -t get_tree | python3 -c 'import json,sys
def walk(n):
    if n.get("pid") and n.get("rect"):
        r = n["rect"]; print(r["x"] + r["width"] // 2, r["y"] + r["height"] // 2); raise SystemExit
    for c in n.get("nodes", []) + n.get("floating_nodes", []): walk(c)
walk(json.load(sys.stdin))')
echo "move $x $y" >&3
sleep 0.3
echo "button 272 1" >&3
waitfor CLOSED
echo "button 272 0" >&3
waitfor 'PASS\|FAIL'
cat "$out"
grep -q ^PASS "$out"
