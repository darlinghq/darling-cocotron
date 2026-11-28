#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-window-activation-refused.m on a headless sway that is told not to give the focus to the
# window titled "activation-refused" when it appears. Usage:
#   appkit-window-activation-refused-wayland.sh <command that runs "appkit-window-activation-refused">
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment. Needs swaymsg and SWAYSOCK.
set -u
swaymsg -q 'no_focus [title="activation-refused"]' || { echo "FAIL: swaymsg"; exit 1; }
out=$(mktemp)
trap 'rm -f "$out"' EXIT
"$@" > "$out" 2>&1 < /dev/null
status=$?
grep -E '^(PASS|FAIL|SKIP|INFO)' "$out"
[ $status = 0 ] || { echo "FAIL: exit status $status"; cat "$out"; }
exit $status
