#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of cgevent-source-key-state-no-runloop on Wayland: as the program asks for them, types the keys B and N on
# a virtual keyboard ($VIRTUAL_KEYBOARD, a built tests/virtual-keyboard-keys.c, whose keys have the key codes of a PC
# keyboard); once it waits for the left button, clicks over its window with a virtual pointer ($VIRTUAL_POINTER, a
# built tests/wayland-virtual-pointer.c). $WAYLAND_DISPLAY, $XDG_RUNTIME_DIR and $SWAYSOCK must name a headless sway
# whose windows float. Usage:
#   cgevent-source-key-state-no-runloop-wayland.sh <command that runs cgevent-source-key-state-no-runloop>
# Needs swaymsg and python3.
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

for _ in $(seq 50); do grep -q '^READY' "$vpout" && break; sleep 0.1; done
grep -q '^READY' "$vpout" || { echo "FAIL: no virtual pointer"; cat "$vpout"; exit 1; }
for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
swaymsg -q '[title="key-state-no-runloop"] move position 200 200, focus'
sleep 0.5

for _ in $(seq 100); do grep -q '^WAITKEY$' "$out" && break; sleep 0.1; done
sleep 0.5
"$keys" 300 48:1 w800 48:0 > /dev/null

for _ in $(seq 100); do grep -q '^WAITKEY2' "$out" && break; sleep 0.1; done
sleep 0.5
"$keys" 300 49:1 w800 49:0 > /dev/null

for _ in $(seq 300); do grep -q '^WAITBUTTON$' "$out" && break; sleep 0.1; done
center=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "key-state-no-runloop" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["x"] + r["width"] // 2, r["y"] + r["height"] // 2)
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))')
[ -n "$center" ] || { echo "FAIL: the window is not on screen"; cat "$out"; exit 1; }
PX=${center% *} PY=${center#* }
echo "abs $((PX - 20)) $((PY - 20))" >&3; sleep 0.3
echo "abs $PX $PY" >&3; sleep 0.5
echo "button 272 1" >&3; sleep 0.8
echo "button 272 0" >&3

for _ in $(seq 300); do grep -q '^WAITBUTTON2' "$out" && break; sleep 0.1; done
sleep 0.5
echo "button 272 1" >&3; sleep 0.8
echo "button 272 0" >&3

for _ in $(seq 300); do grep -q ^WAITBUTTON2 "$out" && break; sleep 0.1; done
sleep 0.5
echo "button 272 1" >&3; sleep 0.8
echo "button 272 0" >&3

for _ in $(seq 400); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
