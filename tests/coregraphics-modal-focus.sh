#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of coregraphics-modal-click on the headless sway named by $SWAYSOCK, $WAYLAND_DISPLAY and $XDG_RUNTIME_DIR: the
# focus goes to the document window and back to the modal window while the program is busy, so that the program learns of
# both at once. The modal window may be mapped again for that, but then it has to stay: the windows that sway maps are
# counted. Needs python3 and swaymsg.
# The compositor must float the windows (sway: for_window [title=".*"] floating enable).
# Usage: coregraphics-modal-focus.sh <command that runs coregraphics-modal-click 12 4>
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment.
set -u
work=$(mktemp -d)
out=$work/out
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid $watch 2>/dev/null; rm -rf "$work"' EXIT
watch=
for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }

# the ids of the program's toplevels, the largest (the document window) first
ids=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
found = []
def walk(n):
    if n.get("shell") == "xdg_shell":
        found.append((-n["rect"]["width"] * n["rect"]["height"], n["id"]))
    for c in n.get("nodes", []) + n.get("floating_nodes", []):
        walk(c)
walk(json.load(sys.stdin))
print(*[i for _, i in sorted(found)])')
read -r document modal rest <<< "$ids"
[ -n "${modal:-}" ] || { echo "FAIL: the two windows are not shown"; exit 1; }
swaymsg -t subscribe -m '["window"]' > "$work/events" &
watch=$!
sleep 0.5
swaymsg -q "[con_id=$document] focus"
sleep 0.5
swaymsg -q "[con_id=$modal] focus"
sleep 7
mapped=$(grep -c '"change": *"new"' "$work/events")
focused=$(swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("shell") == "xdg_shell" and n.get("focused"):
        print(n["rect"]["width"])
    for c in n.get("nodes", []) + n.get("floating_nodes", []):
        walk(c)
walk(json.load(sys.stdin))')
status=0
if [ "$mapped" -le 2 ]; then echo "PASS: the windows stay on the screen ($mapped mapped again)"; else echo "FAIL: $mapped windows were mapped again"; status=1; fi
if [ "${focused:-0}" = 300 ]; then echo "PASS: the modal window has the focus"; else echo "FAIL: the focus is in the window of width ${focused:-none}"; status=1; fi
echo "RESULT failures=$status"
exit $status
