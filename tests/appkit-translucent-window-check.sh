#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Checks a screenshot taken while tests/appkit-translucent-window.m runs: finds the red square the transparent window
# draws (60x60 points in the middle of the 300x200 point window) and reads the screen 50 points beyond each of its
# edges, which is still inside that window where it draws nothing. None of those pixels may be black. Needs
# ImageMagick (magick).
#   appkit-translucent-window-check.sh <screenshot.png>
set -u
shot=$1
box=$(magick "$shot" -fuzz 10% -fill black +opaque 'srgb(255,0,0)' -fill white -opaque 'srgb(255,0,0)' -format '%@' info: 2>/dev/null)
case "$box" in
	*x*+*+*) ;;
	*) echo "FAIL: no red square on the screen"; exit 1 ;;
esac
echo "red square: $box"
w=${box%%x*}; rest=${box#*x}; h=${rest%%+*}; rest=${rest#*+}; x=${rest%%+*}; y=${rest#*+}
if [ "$w" -lt 50 ] || [ "$h" -lt 50 ] || [ "$w" -gt 200 ] || [ "$h" -gt 200 ]; then
	echo "FAIL: the red area is ${w}x${h}, not the square"; exit 1
fi
# 50 points at the square's scale (60 points wide)
d=$((w * 50 / 60))
cx=$((x + w / 2)); cy=$((y + h / 2))
status=0
for point in "$((x - d)) $cy left" "$((x + w + d)) $cy right" "$cx $((y - d)) top" "$cx $((y + h + d)) bottom"; do
	set -- $point
	rgb=$(magick "$shot" -crop "1x1+$1+$2" -depth 8 -format '%[fx:int(255*r)] %[fx:int(255*g)] %[fx:int(255*b)]' info: 2>/dev/null)
	set -- $rgb $3
	if [ $(($1 + $2 + $3)) -gt 60 ]; then
		echo "PASS: $4 of the square, the screen shows what is below the window ($1 $2 $3)"
	else
		echo "FAIL: $4 of the square, the screen is black ($1 $2 $3)"; status=1
	fi
done
exit $status
