#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# Runs tests/appkit-window-drawing-threads.m and looks at the screen when only the run loop of the main thread still runs:
# the left half of the window has to be red and the right half blue, as the two threads drew them last. On Wayland it needs
# grim, on X11 import, and on both ImageMagick (magick). XDG_RUNTIME_DIR and WAYLAND_DISPLAY, or DISPLAY, name the
# compositor or X server, which shows nothing else in these colours, for the command as well.
#   appkit-window-drawing-threads.sh <command that runs "appkit-window-drawing-threads <seconds>">
set -u
work=$(mktemp -d)
"$@" 8 > "$work/out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 900); do grep -q '^READY' "$work/out" && break; kill -0 $pid 2>/dev/null || break; sleep 0.1; done
read -r _ width height _ scale <<< "$(grep '^READY' "$work/out")"
[ -n "${scale:-}" ] || { echo "FAIL: the program never became ready"; tail -5 "$work/out"; exit 1; }
sleep 2
if [ -n "${WAYLAND_DISPLAY:-}" ]; then grim "$work/shot.png"; else import -window root "$work/shot.png"; fi
status=0
for color in "255,0,0 left red" "0,0,255 right blue"; do
    read -r rgb half name <<< "$color"
    count=$(magick "$work/shot.png" -alpha off -fill black +opaque "rgb($rgb)" -fill white -opaque "rgb($rgb)" -format '%[fx:round(mean*w*h)]' info:)
    want=$(awk "BEGIN { print $width / 2 * $height * $scale * $scale }")
    if [ "$count" = "$want" ]; then echo "ok: the $half half is $name on the screen"
    else echo "FAIL: $count of $want pixels of the $half half are $name on the screen"; status=1; fi
done
wait $pid || status=1
grep -E '^(ok|FAIL|ALL PASSED|round)' "$work/out"
exit $status
