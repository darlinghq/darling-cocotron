#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Launches tests/appkit-first-frame.m several times and checks on a screen capture that the window's first frame is
# there each time. Usage:
#   appkit-first-frame.sh [-n runs] <command that runs "appkit-first-frame">
# With WAYLAND_DISPLAY set the capture is grim's (wlroots compositor), otherwise ImageMagick's import of the X
# display $DISPLAY, which needs a window manager. Needs ImageMagick. Nothing else on the screen may be pure red.
set -u
runs=8
if [ "${1-}" = -n ]; then
    runs=$2
    shift 2
fi
out=$(mktemp)
shot=$(mktemp --suffix=.png)
trap 'rm -f "$out" "$shot"' EXIT

status=0
for i in $(seq "$runs"); do
    "$@" > "$out" 2>&1 < /dev/null &
    pid=$!
    for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
    if grep -q '^READY' "$out"; then
        sleep 1
        if [ -n "${WAYLAND_DISPLAY-}" ]; then grim "$shot"; else import -window root "$shot"; fi
        # The content is 500x300 points; half of it is enough to tell it from a blank window.
        red=$(magick "$shot" -alpha off -fill black +opaque '#FF0000' -fill white -opaque '#FF0000' \
            -format '%[fx:int(mean*w*h)]' info:)
        if [ "${red:-0}" -ge 75000 ]; then
            echo "PASS: run $i: the window is drawn ($red red pixels)"
        else
            echo "FAIL: run $i: the window is blank ($red red pixels)"
            status=1
        fi
    else
        echo "FAIL: run $i: the test never became ready"
        status=1
    fi
    wait $pid || status=1
    grep -q '^PASS no window notification' "$out" || { status=1; cat "$out"; }
done
exit $status
