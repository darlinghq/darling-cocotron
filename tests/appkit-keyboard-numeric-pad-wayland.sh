#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
# Copyright (C) 2027 Marco Rolappe
#
# Driver of appkit-keyboard-numeric-pad on Wayland: types with a virtual keyboard (wtype) into the window
# "kbd-numpad". $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name a headless sway whose windows
# float. Usage:
#   appkit-keyboard-numeric-pad-wayland.sh <command that runs appkit-keyboard-numeric-pad>
# Needs swaymsg and wtype. wtype's keymap has a key code of its own for each keysym, so the keys are
# identified by their keysyms.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2
swaymsg -q '[title="kbd-numpad"] focus'
sleep 0.5

# Every wtype run is a new virtual keyboard: see appkit-keyboard-cgevents-wayland.sh
for key in KP_Add KP_1 KP_Equal Left F5 Home KP_Enter; do
    wtype -s 300 -k $key
    sleep 0.3
done
wtype -s 300 1
sleep 0.3
wtype -s 300 =
sleep 0.3
wtype -s 300 q

for _ in $(seq 300); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
