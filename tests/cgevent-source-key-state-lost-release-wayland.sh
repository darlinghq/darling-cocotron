#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of cgevent-source-key-state-lost-release on Wayland: types Return and N on a virtual keyboard
# ($VIRTUAL_KEYBOARD, a built tests/virtual-keyboard-keys.c, whose keys have the key codes of a PC keyboard), takes the
# window "key-state-lost-release" off the screen with sway's scratchpad (it loses the keyboard focus and nothing takes it),
# lets Return go while it is away, and shows it again; N is held for the whole run. $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and
# $SWAYSOCK must name a headless sway whose windows float. Usage:
#   cgevent-source-key-state-lost-release-wayland.sh <command that runs cgevent-source-key-state-lost-release>
# Needs swaymsg.
set -u
keys=${VIRTUAL_KEYBOARD:?path of the built virtual-keyboard-keys helper}
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid $kb 2>/dev/null; rm -rf "$work"' EXIT
kb=

waitline() { for _ in $(seq 400); do grep -q "$1" "$out" && return 0; sleep 0.1; done; return 1; }

waitline '^READY' || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
swaymsg -q '[title="key-state-lost-release"] move position 200 200, focus'
sleep 0.5
# Return and N go down at once; Return goes up 6 seconds on, N 12 seconds after that.
"$keys" 300 28:1 49:1 w6000 28:0 w12000 49:0 > /dev/null &
kb=$!
waitline '^SEEN' || { echo "FAIL: the keys were not seen"; cat "$out"; exit 1; }
swaymsg -q '[title="key-state-lost-release"] move scratchpad'
# Return is let go about 6 seconds after it went down, while the window is away.
sleep 7
swaymsg -q '[title="key-state-lost-release"] scratchpad show, move position 200 200, focus'
waitline '^CHECKED' || true
wait $kb
for _ in $(seq 100); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
