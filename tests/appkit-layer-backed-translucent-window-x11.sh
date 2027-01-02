#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-layer-backed-translucent-window.m on the X11 display $DISPLAY and checks the screen: the red
# layer-backed view of the transparent window shows, and around it the green window below. Meant for a display
# without a compositing manager (Xvfb with xfwm4 --compositor=off), where the transparent window takes the outline
# of what it shows; with a compositor the check passes too. With "content" (see the program)
# the layers' own window is as large as the transparent one and takes the outline of what the layers draw. Needs ImageMagick (import, convert).
#   appkit-layer-backed-translucent-window-x11.sh <command that runs "appkit-layer-backed-translucent-window [content] <seconds>">
set -u
[ -n "${DISPLAY:-}" ] || { echo "SKIP no DISPLAY"; exit 0; }
work=$(mktemp -d)
: > "$work/out"
"$@" 15 > "$work/out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY' "$work/out" && break; sleep 0.1; done
grep -q '^READY' "$work/out" || { echo "FAIL: the program never became ready"; cat "$work/out"; exit 1; }
read -r _ x y < <(grep '^READY' "$work/out")
sleep 3
import -window root "$work/shot.png"
pixel() {
    convert "$work/shot.png" -format "%[hex:p{$1,$2}]" info: 2>/dev/null | cut -c1-6
}
status=0
middle=$(pixel $((x + 100)) $((y + 100)))
corner=$(pixel $((x + 10)) $((y + 10)))
[ "$middle" = FF0000 ] || { echo "FAIL: the layer-backed view is $middle, not red"; status=1; }
[ "$corner" = 00FF00 ] || { echo "FAIL: around the view the screen is $corner, not the green window below"; status=1; }
wait $pid
[ $status = 0 ] && echo OK || { echo "--- program output:"; cat "$work/out"; }
exit $status
