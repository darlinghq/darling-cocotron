#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
# Copyright (C) 2027 Marco Rolappe
#
# Driver of appkit-keyboard-numeric-pad on X11: presses keys with XTest on $DISPLAY, which must have a window
# manager and the evdev key codes of a PC keyboard, into the window "kbd-numpad". Usage:
#   appkit-keyboard-numeric-pad-x11.sh <command that runs appkit-keyboard-numeric-pad>
# Needs xdotool and a C compiler with the Xlib and XTest headers (for the key injector).
set -u
work=$(mktemp -d)
out=$work/out
here=$(cd "$(dirname "$0")" && pwd)
cc -o "$work/xkeys" "$here/x11-xtest-keys.c" -lX11 -lXtst || { echo "FAIL: cannot build the key injector"; exit 1; }
K() { "$work/xkeys" "$@"; }

"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 1.5

win=$(xdotool search --name '^kbd-numpad$' | head -1)
[ -n "$win" ] || { echo "FAIL: no window"; cat "$out"; exit 1; }
xdotool windowactivate --sync "$win" 2>/dev/null
xdotool windowfocus --sync "$win" 2>/dev/null
sleep 0.4

# keypad +, keypad 1 (KP_End with Num Lock off), keypad =, left arrow, F5, Home, 1 and = of the main block, q (24),
# keypad Enter (104) before it
for code in 86 87 125 113 71 110 10 21 104 24; do
    K 150 $code:1 $code:0
    sleep 0.3
done

for _ in $(seq 600); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
