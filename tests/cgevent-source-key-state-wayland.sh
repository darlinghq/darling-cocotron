#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of cgevent-source-key-state-wayland on Wayland: holds A on a virtual keyboard while the window
# "key-state-wayland" is on another sway workspace, so that the key is down when the window gets the keyboard focus,
# then types B while the window has it. $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name a headless sway
# whose windows float, and $VIRTUAL_KEYBOARD the path of a built tests/virtual-keyboard-keys.c (its keys have the
# key codes of a PC keyboard). Usage:
#   cgevent-source-key-state-wayland.sh <command that runs cgevent-source-key-state-wayland>
# Needs swaymsg.
set -u
keys=${VIRTUAL_KEYBOARD:?path of the built virtual-keyboard-keys helper}
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

for _ in $(seq 300); do grep -q "^READY" "$out" && break; sleep 0.1; done
grep -q "^READY" "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2
swaymsg -q '[title="key-state-wayland"] focus'
sleep 0.5
# the window leaves the focus, a is held, the window comes back while it is held
swaymsg -q workspace key-state-away
sleep 0.5
"$keys" 300 30:1 w4000 30:0 > /dev/null &
holder=$!
sleep 1.5
swaymsg -q workspace 1
sleep 0.5
swaymsg -q '[title="key-state-wayland"] focus'
wait $holder
sleep 0.5
"$keys" 300 48:1 w1000 48:0 > /dev/null

for _ in $(seq 300); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
