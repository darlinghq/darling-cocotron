#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Runs appkit-opengl-above-layer-view in the guest on the X11 display $DISPLAY and checks the screen: the window
# (a layer-backed blue view, with an OpenGL view that draws red above it) is red. Needs ImageMagick (import, magick)
# and the program built for the guest, whose path is the first argument; the second is the darling command.
#   appkit-opengl-above-layer-view.sh <program in the guest> [darling]
set -u
prog=$1; darling=${2:-darling}
[ -n "${DISPLAY:-}" ] || { echo "SKIP no DISPLAY"; exit 0; }
shot=$(mktemp /tmp/aogl.XXXXXX.png)
trap 'rm -f "$shot"' EXIT
timeout -s KILL 60 $darling shell env DISPLAY=$DISPLAY "$prog" 14 </dev/null >/dev/null 2>&1 &
sleep 9
import -window root "$shot"
wait
# the window is 300x200 at the frame position; find red and blue pixels in the screenshot
n_red=$(magick "$shot" -fuzz 8% -fill white -opaque 'srgb(255,0,0)' -fill black +opaque white -format '%[fx:mean*w*h]' info: 2>/dev/null)
n_blue=$(magick "$shot" -fuzz 8% -fill white -opaque 'srgb(0,0,255)' -fill black +opaque white -format '%[fx:mean*w*h]' info: 2>/dev/null)
echo "red pixels: ${n_red%.*}, blue pixels: ${n_blue%.*}"
if [ "${n_red%.*}" -gt 20000 ] && [ "${n_blue%.*}" -lt 2000 ]; then
	echo "PASS the OpenGL view is in front of the layer-backed view"
else
	echo "FAIL the OpenGL view is in front of the layer-backed view"; exit 1
fi
