#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-translucent-window.m on the Wayland compositor $WAYLAND_DISPLAY and checks the screen: around the
# red square that the transparent window draws, the screen shows what is below that window (the green window or the
# desktop), not black. Needs grim and ImageMagick (magick); XDG_RUNTIME_DIR and WAYLAND_DISPLAY name the compositor
# for grim, and the command must run the program with DARLING_APPKIT_BACKEND=wayland and the same WAYLAND_DISPLAY.
#   appkit-translucent-window-wayland.sh <command that runs "appkit-translucent-window <seconds>">
set -u
[ -n "${WAYLAND_DISPLAY:-}" ] || { echo "SKIP no WAYLAND_DISPLAY"; exit 0; }
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
"$@" 12 > "$work/out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY' "$work/out" && break; sleep 0.1; done
grep -q '^READY' "$work/out" || { echo "FAIL: the program never became ready"; cat "$work/out"; exit 1; }
sleep 2
grim "$work/shot.png"
"$here/appkit-translucent-window-check.sh" "$work/shot.png"
status=$?
wait $pid
[ $status = 0 ] || { echo "--- program output:"; cat "$work/out"; }
exit $status
