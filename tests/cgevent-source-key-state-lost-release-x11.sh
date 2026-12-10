#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of cgevent-source-key-state-lost-release on X11: types Return and N with XTest (xdotool) on $DISPLAY, which
# must have a window manager, moves the keyboard focus to the root window (the program's window "key-state-lost-release"
# loses it), lets go of Return there, and gives the focus back; N is let go at the end. Usage:
#   cgevent-source-key-state-lost-release-x11.sh <command that runs cgevent-source-key-state-lost-release>
# Needs xdotool.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

waitline() { for _ in $(seq 400); do grep -q "$1" "$out" && return 0; sleep 0.1; done; return 1; }

waitline '^READY' || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
window=$(xdotool search --name '^key-state-lost-release$' | head -n 1)
[ -n "$window" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
xdotool windowfocus "$window" 2>/dev/null
sleep 0.5
xdotool keydown Return keydown n
waitline '^SEEN' || { echo "FAIL: the keys were not seen"; cat "$out"; exit 1; }
sleep 0.3
root=$(xdotool getdisplaygeometry >/dev/null && xwininfo -root | awk '/Window id/ {print $4}')
xdotool windowfocus "$root"
sleep 0.5
xdotool keyup Return
sleep 1
xdotool windowfocus "$window"
waitline '^CHECKED' || true
xdotool keyup n
for _ in $(seq 100); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
