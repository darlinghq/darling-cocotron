#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-wayland-metal-layer-window-geometry: when the test reports READY, focuses its window in the headless
# sway ($SWAYSOCK; windows float) and moves a virtual pointer (VIRTUAL_POINTER, the path of a built
# tests/wayland-virtual-pointer.c) over it and out again. $WAYLAND_DISPLAY and $XDG_RUNTIME_DIR name the sway; the
# test runs under that display. Usage:
#   appkit-wayland-metal-layer-window-geometry.sh <command that runs appkit-wayland-metal-layer-window-geometry>
# Needs swaymsg.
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
for _ in $(seq 600); do grep -q -E '^(READY|SKIP)' "$out" && break; sleep 0.1; done
if grep -q '^SKIP' "$out"; then cat "$out"; exit 0; fi
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
swaymsg -q '[title="metal-window-geometry"] move position 200 200, focus'
sleep 0.5
echo "abs 1850 1050" >&3
sleep 0.3
# into the window, over the Metal view, and around
for point in "300 300" "400 400" "500 450" "420 380" "1850 1050"; do
	echo "abs $point" >&3
	sleep 0.7
done
echo "button 272 1" >&3
echo "button 272 0" >&3
wait $pid
status=$?
cat "$out"
exit $status
