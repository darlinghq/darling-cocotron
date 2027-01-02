#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling Contributors
#
# Checks that a Wayland tiled resizable window whose content constraints require a wider frame
# than the tile keeps the compositor's tiled size across repeated layout passes, and resumes
# fitting once un-tiled (tests/appkit-window-fit-compositor-bound-size.m --wayland).
# Usage:
#   appkit-window-fit-compositor-bound-size.sh <directory> <command prefix taking "--wayland <directory> <secs> <minWidth>">
set -u
dir=$1; shift
out_w=$(swaymsg -t get_outputs | python3 -I -c '
import json, sys
outs = json.load(sys.stdin)
print(max((o.get("rect", {}).get("width", 1280) for o in outs), default=1280))')
min_w=$((out_w + 200))
out=$(mktemp)
"$@" --wayland "$dir" 60 "$min_w" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'touch "$dir/done"; kill $pid 2>/dev/null; rm -f "$out"' EXIT

for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: test never became ready"; cat "$out"; exit 1; }

sway_size() {
    swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "fit-win" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["width"], r["height"])
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))'
}
frame() { grep '^frame ' "$out" | tail -1 | cut -d' ' -f2-; }

for _ in $(seq 300); do [ -n "$(sway_size)" ] && [ -n "$(frame)" ] && break; sleep 0.1; done
swaymsg -q '[title="fit-win"] floating disable'
sleep 1.5
tiled=$(sway_size)
status=0
if [ "$tiled" = "$(frame)" ]; then
    echo "PASS: tiled size adopted: $tiled (min_w=$min_w)"
else
    echo "FAIL: tiled size mismatch: sway=$tiled frame=$(frame)"
    status=1
fi

touch "$dir/go"
for _ in $(seq 300); do grep -q '^AFTER_GO ' "$out" && break; sleep 0.1; done
after_go=$(grep '^AFTER_GO ' "$out" | tail -1 | cut -d' ' -f2-)
if [ "$after_go" = "$tiled" ] && [ "$(sway_size)" = "$tiled" ]; then
    echo "PASS: tiled window kept compositor size after repeated constraint fits: $after_go"
else
    echo "FAIL: after repeated constraint fits: after_go=$after_go sway=$(sway_size) expected=$tiled"
    status=1
fi

swaymsg -q '[title="fit-win"] floating enable'
sleep 1.5
touch "$dir/float"
for _ in $(seq 300); do grep -q '^AFTER_FLOAT ' "$out" && break; sleep 0.1; done
after_float_w=$(grep '^AFTER_FLOAT ' "$out" | tail -1 | awk '{print $2}')
if [ -n "$after_float_w" ] && awk "BEGIN { exit !($after_float_w >= $min_w - 0.5) }"; then
    echo "PASS: floating window resumed constraint fitting: width=$after_float_w (min_w=$min_w)"
else
    echo "FAIL: floating window did not refit to >= $min_w: after_float=$(grep '^AFTER_FLOAT ' "$out" | tail -1)"
    status=1
fi

[ $status = 0 ] || { echo "--- test output:"; cat "$out"; }
exit $status
