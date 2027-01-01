#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-translucent-window.m on the X11 display $DISPLAY and checks the screen: around the red square
# that the transparent window draws, the screen shows what is below that window (the green window), not black.
# Meant for a display without a compositing manager (Xvfb with a window manager that does not composite, such as
# xfwm4 --compositor=off), where the transparent window has to take the outline of what it draws; with a compositor
# the check passes too. Needs ImageMagick (import, magick).
#   appkit-translucent-window-x11.sh <command that runs "appkit-translucent-window <seconds>">
set -u
[ -n "${DISPLAY:-}" ] || { echo "SKIP no DISPLAY"; exit 0; }
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
"$@" 12 > "$work/out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY' "$work/out" && break; sleep 0.1; done
grep -q '^READY' "$work/out" || { echo "FAIL: the program never became ready"; cat "$work/out"; exit 1; }
sleep 2
import -window root "$work/shot.png"
"$here/appkit-translucent-window-check.sh" "$work/shot.png"
status=$?
wait $pid
[ $status = 0 ] || { echo "--- program output:"; cat "$work/out"; }
exit $status
