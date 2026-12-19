#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-x11-size-limits-programmatic-resize on $DISPLAY (an X server with no window manager, as Xvfb):
# runs a window manager that refuses resizes outside the window's size hints in force (x11-strict-hints-wm.c, built
# with cc and libX11), then the test, and checks with xwininfo that each window has the size the test reports for it
# and that the content has the size its constraints ask for. Usage:
#   appkit-x11-size-limits-programmatic-resize-x11.sh <command that runs appkit-x11-size-limits-programmatic-resize>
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
status=0
# check <window name> <expected content width> <expected content height>
check() {
    local win info width height line fw fh cw ch
    win=$(xdotool search --name "^$1\$" | head -1)
    [ -n "$win" ] || { echo "FAIL: no window $1"; status=1; return; }
    info=$(xwininfo -id "$win")
    width=$(echo "$info" | sed -n 's/^ *Width: *//p')
    height=$(echo "$info" | sed -n 's/^ *Height: *//p')
    line=$(grep "^FRAME $1 " "$out")
    read -r _ _ fw fh cw ch <<< "$line"
    if [ "$cw" != "$2" ] || [ "$ch" != "$3" ]; then echo "FAIL: $1: content ${cw}x${ch}, wanted $2x$3"; status=1
    elif [ "$width" != "$fw" ] || [ "$height" != "$fh" ]; then echo "FAIL: $1: the X window is ${width}x${height}, the frame ${fw}x${fh}"; status=1
    else echo "PASS: $1 (content ${cw}x${ch}, X window ${width}x${height})"; fi
}
check limits-max 640 480
check limits-min 200 150
wait $pid
[ $status = 0 ] && echo "PASS: appkit-x11-size-limits-programmatic-resize"
exit $status
