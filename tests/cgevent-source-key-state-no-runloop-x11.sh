#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of cgevent-source-key-state-no-runloop on X11: as the program asks for them, types the keys B and N with XTest
# (xdotool) on $DISPLAY, which must have a window manager, and clicks the left button over its window
# "key-state-no-runloop". Usage:
#   cgevent-source-key-state-no-runloop-x11.sh <command that runs cgevent-source-key-state-no-runloop>
# Needs xdotool.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
window=$(xdotool search --name '^key-state-no-runloop$' | head -n 1)
[ -n "$window" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
xdotool windowfocus "$window" 2>/dev/null
sleep 0.5

for _ in $(seq 100); do grep -q '^WAITKEY$' "$out" && break; sleep 0.1; done
sleep 0.5
xdotool keydown b
sleep 0.8
xdotool keyup b

for _ in $(seq 100); do grep -q '^WAITKEY2' "$out" && break; sleep 0.1; done
sleep 0.5
xdotool keydown n
sleep 0.8
xdotool keyup n

for _ in $(seq 300); do grep -q '^WAITBUTTON$' "$out" && break; sleep 0.1; done
xdotool mousemove --window "$window" 150 100
sleep 0.5
xdotool mousedown 1
sleep 0.8
xdotool mouseup 1

for _ in $(seq 300); do grep -q '^WAITBUTTON2' "$out" && break; sleep 0.1; done
sleep 0.5
xdotool mousedown 1
sleep 0.8
xdotool mouseup 1

for _ in $(seq 400); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
