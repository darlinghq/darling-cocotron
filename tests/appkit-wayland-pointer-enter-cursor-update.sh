#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-wayland-pointer-enter-cursor-update on a headless sway with a virtual pointer: puts the pointer at a
# point outside the window, then moves the floating window under the pointer with swaymsg, which makes the pointer
# enter the window without a motion event. $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name the compositor and
# VIRTUAL_POINTER the built tests/wayland-virtual-pointer.c. Usage:
#   appkit-wayland-pointer-enter-cursor-update.sh <command that runs appkit-wayland-pointer-enter-cursor-update>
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
sleep 2
# the window far away from the pointer, the pointer at 1200,700 over the empty output
swaymsg -q '[title="pointer-enter-cursor-update"] move position 20 20'
sleep 0.5
echo "move 1200 700" >&3
for _ in $(seq 50); do grep -q '^MOVED' "$vpout" && break; sleep 0.1; done
sleep 1
n0=$(grep -c '^CURSORUPDATE' "$out")
# the window under the pointer: no pointer motion, only the enter
swaymsg -q '[title="pointer-enter-cursor-update"] move position 1100 600'
sleep 1.5
n1=$(grep -c '^CURSORUPDATE' "$out")
echo "cursorUpdate before the move: $n0, after: $n1"
for _ in $(seq 300); do grep -q -E '^(PASS|FAIL)' "$out" && break; sleep 0.1; done
cat "$out"
if [ "$n1" -gt "$n0" ] && grep -q '^PASS' "$out"; then echo "PASS driver"; exit 0; fi
echo "FAIL driver"; exit 1
