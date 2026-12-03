#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of iohid-builtin-input on Wayland: as the program asks for them, types on a virtual keyboard
# ($VIRTUAL_KEYBOARD, a built tests/virtual-keyboard-keys.c, whose keys have the key codes of a PC keyboard) and
# clicks, moves and turns the wheel with a virtual pointer ($VIRTUAL_POINTER, a built tests/wayland-virtual-pointer.c).
# $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name a headless sway whose windows float. Usage:
#   iohid-builtin-input-wayland.sh <command that runs iohid-builtin-input>
# Needs swaymsg and python3. The host's input devices must not be readable by the guest (the program says SKIP otherwise).
set -u
keys=${VIRTUAL_KEYBOARD:?path of the built virtual-keyboard-keys helper}
pointer=${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}
work=$(mktemp -d)
out=$work/out vpout=$work/pointer
mkfifo "$work/fifo"
"$pointer" < "$work/fifo" > "$vpout" 2>&1 &
vp=$!
exec 3> "$work/fifo"
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'exec 3>&-; kill $pid $vp 2>/dev/null; rm -rf "$work"' EXIT

waitfor() { for _ in $(seq ${2:-300}); do grep -qE "^($1)$" "$out" && return 0; sleep 0.1; done; return 1; }

for _ in $(seq 50); do grep -q '^READY' "$vpout" && break; sleep 0.1; done
grep -q '^READY' "$vpout" || { echo "FAIL: no virtual pointer"; cat "$vpout"; exit 1; }
waitfor "READY|SKIP.*|FAIL .*" 1200 || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
if grep -q "^SKIP" "$out"; then cat "$out"; exit 0; fi
if grep -q "^FAIL" "$out"; then cat "$out"; exit 1; fi
swaymsg -q '[title="iohid-builtin-input"] move position 200 200, focus'
sleep 0.5
center=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "iohid-builtin-input" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"] + r["width"] // 2, r["y"] + r["height"] // 2)
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))')
[ -n "$center" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
PX=${center% *} PY=${center#* }
echo "abs $PX $PY" >&3; sleep 0.5

# evdev key codes: A 30, Left Shift 42, Return 28, Space 57, Up 103, Left 105, 1 is 2, Escape 1
waitfor WAITKEY || { echo "FAIL: the program did not ask for WAITKEY"; cat "$out"; exit 1; }; sleep 0.5
"$keys" 300 30:1 w800 30:0 > /dev/null

waitfor WAITSHIFT || { echo "FAIL: the program did not ask for WAITSHIFT"; cat "$out"; exit 1; }; sleep 0.5
"$keys" 300 42:1 w800 42:0 > /dev/null

waitfor WAITKEYS || { echo "FAIL: the program did not ask for WAITKEYS"; cat "$out"; exit 1; }; sleep 0.5
for code in 28 57 103 105 2 1; do "$keys" 100 $code:1 w300 $code:0 w300 > /dev/null; done

# BTN_LEFT 272, BTN_RIGHT 273, BTN_MIDDLE 274
waitfor WAITBUTTONS || { echo "FAIL: the program did not ask for WAITBUTTONS"; cat "$out"; exit 1; }; sleep 0.5
for code in 272 273 274; do
    echo "button $code 1" >&3; sleep 0.4
    echo "button $code 0" >&3; sleep 0.4
done

waitfor WAITMOVE || { echo "FAIL: the program did not ask for WAITMOVE"; cat "$out"; exit 1; }; sleep 0.5
echo "rel 60 40" >&3

waitfor WAITMOVE2 600 || { echo "FAIL: the program did not ask for WAITMOVE2"; cat "$out"; exit 1; }; sleep 0.5
echo "rel -30 -20" >&3

waitfor WAITSCROLL || { echo "FAIL: the program did not ask for WAITSCROLL"; cat "$out"; exit 1; }; sleep 0.5
echo "wheel 0 -1" >&3; sleep 0.5
echo "wheel 0 1" >&3

waitfor "ALL PASSED|FAILED [0-9]+" 300
wait $pid
status=$?
cat "$out"
exit $status
