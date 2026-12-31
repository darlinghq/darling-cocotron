#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling contributors
#
# Driver of appkit-wayland-pointer-lock-threads: puts the pointer over a place where one of its two windows lies on the other,
# and moves the upper one away and back, so that the pointer is over the one and the other. The focus stays where it is.
# Usage:
#   appkit-wayland-pointer-lock-threads.sh <command that runs appkit-wayland-pointer-lock-threads>
# $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK name a headless sway whose windows float; $VIRTUAL_POINTER is the built
# tests/wayland-virtual-pointer.c. Needs swaymsg.
set -u
work=$(mktemp -d)
out=$work/out
mkfifo "$work/fifo"
"${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}" < "$work/fifo" > "$work/pointer" 2>&1 &
vp=$!
exec 3> "$work/fifo"
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'exec 3>&-; kill $pid $vp 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY$' "$out" && break; sleep 0.1; done
grep -q '^READY$' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
swaymsg -q focus_follows_mouse no
swaymsg -q '[title="pointer-lock-a"] move position 200 200; [title="pointer-lock-b"] move position 300 300'
sleep 0.3
echo "rel 500 400" >&3
while kill -0 $pid 2>/dev/null; do
    for x in 800 300; do swaymsg -q "[title=\"pointer-lock-b\"] move position $x 300" 2>/dev/null; sleep 0.005; done
done
wait $pid
rc=$?
cat "$out"
grep -qE '^(ALL PASSED|FAILED)' "$out" || { echo "FAIL: the program ended early ($rc)"; exit 1; }
exit $rc
