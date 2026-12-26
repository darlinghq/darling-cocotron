#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-child-window-stacking.m and checks the screen: the red square the child window draws must be
# shown in front of the green parent window (the screen 50 points beyond each edge of the square is green). Needs
# ImageMagick (magick), and grim for Wayland or import (ImageMagick) for X11. For x11, DISPLAY names the server; for
# wayland, XDG_RUNTIME_DIR and WAYLAND_DISPLAY name the compositor. The command must run the program on the same
# display (DARLING_APPKIT_BACKEND set to match).
#   appkit-child-window-stacking.sh x11|wayland <command that runs "appkit-child-window-stacking <seconds>">
set -u
backend=$1; shift
case "$backend" in
	x11) [ -n "${DISPLAY:-}" ] || { echo "SKIP no DISPLAY"; exit 0; } ;;
	wayland) [ -n "${WAYLAND_DISPLAY:-}" ] || { echo "SKIP no WAYLAND_DISPLAY"; exit 0; } ;;
	*) echo "usage: $0 x11|wayland command..."; exit 2 ;;
esac
work=$(mktemp -d)
"$@" 12 > "$work/out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 900); do grep -q '^READY' "$work/out" && break; sleep 0.1; done
grep -q '^READY' "$work/out" || { echo "FAIL: the program never became ready"; cat "$work/out"; exit 1; }
sleep 1
if [ "$backend" = x11 ]; then import -window root "$work/shot.png"; else grim "$work/shot.png"; fi

status=0
box=$(magick "$work/shot.png" -fuzz 10% -fill black +opaque 'srgb(255,0,0)' -fill white -opaque 'srgb(255,0,0)' -format '%@' info: 2>/dev/null)
case "$box" in
	0x*|*x0+*) box="" ;;
	*x*+*+*) ;;
	*) box="" ;;
esac
if [ -z "$box" ]; then
	echo "FAIL: no red square on the screen: the child window is not in front of its parent"
	status=1
else
	echo "red square: $box"
	w=${box%%x*}; rest=${box#*x}; h=${rest%%+*}; rest=${rest#*+}; x=${rest%%+*}; y=${rest#*+}
	if [ "$w" -lt 50 ] || [ "$h" -lt 50 ] || [ "$w" -gt 200 ] || [ "$h" -gt 200 ]; then
		echo "FAIL: the red area is ${w}x${h}, not the square"; status=1
	else
		d=$((w * 50 / 60))
		cx=$((x + w / 2)); cy=$((y + h / 2))
		for point in "$((x - d)) $cy left" "$((x + w + d)) $cy right" "$cx $((y - d)) top" "$cx $((y + h + d)) bottom"; do
			set -- $point
			rgb=$(magick "$work/shot.png" -crop "1x1+$1+$2" -depth 8 -format '%[fx:int(255*r)] %[fx:int(255*g)] %[fx:int(255*b)]' info: 2>/dev/null)
			set -- $rgb $3
			if [ "$2" -gt 200 ] && [ "$1" -lt 60 ] && [ "$3" -lt 60 ]; then
				echo "PASS: $4 of the square, the parent window shows ($1 $2 $3)"
			else
				echo "FAIL: $4 of the square, not the green parent window ($1 $2 $3)"; status=1
			fi
		done
	fi
fi
[ $status = 0 ] && echo "PASS: the child window is shown over its parent"
wait $pid
[ $status = 0 ] || { echo "--- program output:"; cat "$work/out"; }
exit $status
