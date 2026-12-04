#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-x11-fixed-size-window-resize on $DISPLAY (an X server with no window manager, as Xvfb): runs a
# window manager that refuses resizes outside the window's current size hints (x11-strict-hints-wm.c, built with cc
# and libX11), then the test, and checks with xwininfo that the window is 640x480 and with import that its drawing
# covers the new size. Usage:
#   appkit-x11-fixed-size-window-resize-x11.sh <command that runs appkit-x11-fixed-size-window-resize>
set -u
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
out=$work/out
wmpid=
pid=
trap 'kill $pid $wmpid 2>/dev/null; rm -rf "$work"' EXIT
cc -o "$work/wm" "$here/x11-strict-hints-wm.c" -lX11 || { echo "FAIL: cannot build the window manager"; exit 1; }
"$work/wm" > "$work/wm.out" 2>&1 &
wmpid=$!
for _ in $(seq 50); do grep -q '^READY' "$work/wm.out" && break; sleep 0.1; done
grep -q '^READY' "$work/wm.out" || { echo "FAIL: the window manager did not start"; cat "$work/wm.out"; exit 1; }

"$@" > "$out" 2>&1 < /dev/null &
pid=$!
for _ in $(seq 300); do grep -q '^RESIZED' "$out" && break; sleep 0.1; done
grep -q '^RESIZED' "$out" || { echo "FAIL: the test never finished its resize"; cat "$out"; exit 1; }
win=$(xdotool search --name '^fixed-size-resize$' | head -1)
[ -n "$win" ] || { echo "FAIL: no window"; cat "$out"; exit 1; }
info=$(xwininfo -id "$win")
width=$(echo "$info" | sed -n 's/^ *Width: *//p')
height=$(echo "$info" | sed -n 's/^ *Height: *//p')
echo "window ${width}x${height}"
status=0
if [ "$width" != 640 ] || [ "$height" != 480 ]; then
    echo "FAIL: the window is ${width}x${height}, not 640x480"
    status=1
fi
pixel=$(import -window "$win" -crop 1x1+600+440 txt:- 2>/dev/null | tail -n 1)
case $pixel in
    *"#FF0000"*|*"#FFFF00000000"*) ;;
    *) echo "FAIL: the drawing does not cover the new size: $pixel"; status=1;;
esac
wait $pid
[ $status = 0 ] && echo "PASS: appkit-x11-fixed-size-window-resize"
exit $status
