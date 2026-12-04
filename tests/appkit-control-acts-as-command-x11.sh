#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-control-acts-as-command on $DISPLAY (which must have a window manager): types Ctrl+C, Ctrl+V and
# Ctrl+A into the window "control-acts-as-command" with xdotool. Usage:
#   appkit-control-acts-as-command-x11.sh <command that runs appkit-control-acts-as-command [ctrl]>
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 1.5
win=$(xdotool search --name '^control-acts-as-command$' | head -1)
[ -n "$win" ] || { echo "FAIL: no window"; cat "$out"; exit 1; }
xdotool windowactivate --sync "$win" 2>/dev/null
xdotool windowfocus --sync "$win" 2>/dev/null
sleep 0.5
xdotool key --delay 200 ctrl+c
sleep 0.3
xdotool key --delay 200 ctrl+v
sleep 0.3
xdotool key --delay 200 ctrl+a
for _ in $(seq 300); do grep -q -E '^(PASS|FAIL)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
