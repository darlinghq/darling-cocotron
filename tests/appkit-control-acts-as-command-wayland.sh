#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-control-acts-as-command on a headless sway: types Ctrl+C, Ctrl+V and Ctrl+A with a virtual keyboard
# (wtype) into the window "control-acts-as-command". $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name the
# compositor, whose windows float. Usage:
#   appkit-control-acts-as-command-wayland.sh <command that runs appkit-control-acts-as-command [ctrl]>
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2
swaymsg -q '[title="control-acts-as-command"] focus'
sleep 0.5
# every wtype run is a new virtual keyboard: pause so that the client binds it before the keys
wtype -s 300 -M ctrl c -m ctrl
sleep 0.3
wtype -s 300 -M ctrl v -m ctrl
sleep 0.3
wtype -s 300 -M ctrl a -m ctrl
for _ in $(seq 300); do grep -q -E '^(PASS|FAIL)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
