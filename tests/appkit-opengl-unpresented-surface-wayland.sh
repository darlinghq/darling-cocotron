#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Runs appkit-opengl-unpresented-surface.m on the wlroots compositor $WAYLAND_DISPLAY (for example a headless sway) and
# checks a screenshot at each stage it announces: the window shows the expected color. Needs grim and ImageMagick.
#   appkit-opengl-unpresented-surface-wayland.sh <runner> <program in the guest>
# <runner> runs a guest command with the Wayland backend (for example "darling shell env DARLING_APPKIT_BACKEND=wayland").
set -u
[ $# = 2 ] && [ -n "${WAYLAND_DISPLAY:-}" ] || { echo "usage (in a Wayland session): $0 <runner> <guest program>" >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
timeout -s KILL 120 $1 "$2" stages </dev/null >"$work/out" 2>&1 &
guest=$!
status=0
seen=0
while kill -0 $guest 2>/dev/null || [ "$(grep -c '^STAGE' "$work/out")" -gt $seen ]; do
    if [ "$(grep -c '^STAGE' "$work/out")" -le $seen ]; then
        sleep 0.2
        continue
    fi
    seen=$((seen + 1))
    read -r _ color what < <(grep '^STAGE' "$work/out" | sed -n ${seen}p | tr -d '\r')
    sleep 1.5
    case $color in r) rgb='#ff0000' ;; g) rgb='#00ff00' ;; b) rgb='#0000ff' ;; esac
    grim "$work/shot.png"
    pixels=$(magick "$work/shot.png" -fuzz 8% -fill black +opaque "$rgb" -fill white -opaque "$rgb" -format '%[fx:round(mean*w*h)]' info:)
    if [ "$pixels" -gt 40000 ]; then echo "PASS $what"; else echo "FAIL $what ($pixels pixels)"; status=1; fi
done
wait $guest || status=1
grep -E '^(PASS|FAIL)' "$work/out"
[ $seen = 5 ] || { echo "FAIL only $seen of 5 stages"; status=1; }
[ $status = 0 ] && echo PASS || echo FAIL
exit $status
