#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Drives tests/cg-lost-button-release.m with XTest (xdotool) on $DISPLAY. Usage:
#   cg-lost-button-release-x11.sh <command that runs cg-lost-button-release>
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'xdotool mouseup 1; kill $pid 2>/dev/null; rm -rf "$work"' EXIT

waitfor() {
    for _ in $(seq 600); do grep -q "^$1" "$out" && return 0; sleep 0.1; done
    echo "FAIL: no $1"; cat "$out"; exit 1
}
waitfor READY
read -r _ x y < <(grep ^READY "$out")
xdotool mousemove "$x" "$y"
sleep 0.3
xdotool mousedown 1
waitfor CLOSED
# X11 knows the button is still held
grep -q "^CLOSED held=1" "$out" || { echo "FAIL: up while held"; cat "$out"; exit 1; }
xdotool mouseup 1
waitfor 'PASS\|FAIL'
cat "$out"
grep -q ^PASS "$out"
