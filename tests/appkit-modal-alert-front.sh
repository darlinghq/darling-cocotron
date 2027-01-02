#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2027 Lubos Dolezel
#
# Driver of appkit-modal-alert-front on the headless sway named by $SWAYSOCK, $WAYLAND_DISPLAY and $XDG_RUNTIME_DIR, or,
# without SWAYSOCK, on the X server of $DISPLAY with a window manager: checks on the screen that the red accessory view
# of the alert (300x80) is not covered. Needs python3 with PIL, and grim or ImageMagick's import.
# The compositor must float the windows (sway: for_window [title=".*"] floating enable).
# Usage: appkit-modal-alert-front.sh <command that runs appkit-modal-alert-front nested|session>
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY (or DISPLAY, without it) in the command's environment.
# SHOT names a file to keep the screenshot in.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2
if [ -n "${SWAYSOCK:-}" ]; then grim -t png "$work/shot.png"; else import -window root "$work/shot.png"; fi
[ -z "${SHOT:-}" ] || cp "$work/shot.png" "$SHOT"
python3 -I -c '
import sys
from PIL import Image
image = Image.open(sys.argv[1]).convert("RGB")
red = sum(1 for r, g, b in image.getdata() if r > 200 and g < 60 and b < 60)
ok = red >= 0.9 * 300 * 80
print("%s: %d of %d pixels of the alert show" % ("PASS" if ok else "FAIL", min(red, 24000), 24000))
sys.exit(0 if ok else 1)' "$work/shot.png"
status=$?
kill $pid 2>/dev/null; wait $pid 2>/dev/null
echo "RESULT failures=$status"
exit $status
