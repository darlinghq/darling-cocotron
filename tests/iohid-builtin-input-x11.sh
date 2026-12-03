#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of iohid-builtin-input on X11: as the program asks for them, types and moves with XTest (xdotool) on
# $DISPLAY, which must have a window manager, over its window "iohid-builtin-input". Usage:
#   iohid-builtin-input-x11.sh <command that runs iohid-builtin-input>
# Needs xdotool. The host's input devices must not be readable by the guest (the program says SKIP otherwise).
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

waitfor() { for _ in $(seq ${2:-300}); do grep -qE "^($1)$" "$out" && return 0; sleep 0.1; done; return 1; }

waitfor "READY|SKIP.*|FAIL .*" 1200 || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
if grep -q "^SKIP" "$out"; then cat "$out"; exit 0; fi
if grep -q "^FAIL" "$out"; then cat "$out"; exit 1; fi
window=$(xdotool search --name '^iohid-builtin-input$' | head -n 1)
[ -n "$window" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
xdotool windowfocus "$window" 2>/dev/null
xdotool mousemove --window "$window" 150 100
sleep 0.5

waitfor WAITKEY || { echo "FAIL: the program did not ask for WAITKEY"; cat "$out"; exit 1; }; sleep 0.5
xdotool keydown a; sleep 0.8; xdotool keyup a

waitfor WAITSHIFT || { echo "FAIL: the program did not ask for WAITSHIFT"; cat "$out"; exit 1; }; sleep 0.5
xdotool keydown Shift_L; sleep 0.8; xdotool keyup Shift_L

waitfor WAITKEYS || { echo "FAIL: the program did not ask for WAITKEYS"; cat "$out"; exit 1; }; sleep 0.5
for key in Return space Up Left 1 Escape; do xdotool keydown $key; sleep 0.3; xdotool keyup $key; sleep 0.3; done

waitfor WAITBUTTONS || { echo "FAIL: the program did not ask for WAITBUTTONS"; cat "$out"; exit 1; }; sleep 0.5
for button in 1 3 2; do xdotool mousedown $button; sleep 0.4; xdotool mouseup $button; sleep 0.4; done

waitfor WAITMOVE || { echo "FAIL: the program did not ask for WAITMOVE"; cat "$out"; exit 1; }; sleep 0.5
xdotool mousemove_relative -- 60 40

waitfor WAITMOVE2 600 || { echo "FAIL: the program did not ask for WAITMOVE2"; cat "$out"; exit 1; }; sleep 0.5
xdotool mousemove_relative -- -30 -20

waitfor WAITSCROLL || { echo "FAIL: the program did not ask for WAITSCROLL"; cat "$out"; exit 1; }; sleep 0.5
xdotool click 4; sleep 0.5; xdotool click 5

waitfor "ALL PASSED|FAILED [0-9]+" 300
wait $pid
status=$?
cat "$out"
exit $status
