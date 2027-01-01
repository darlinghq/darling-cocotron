#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
# Runs tests/appkit-wayland-window-under-pointer.m ($1) against a headless sway (1920x1080 output, windows floating
# and centred) whose environment is exported (WAYLAND_DISPLAY with an absolute socket path, XDG_RUNTIME_DIR), with a
# virtual pointer (VIRTUAL_POINTER, the path of a built tests/wayland-virtual-pointer.c). The pointer moves only for
# the first step; the later ones press or scroll where it is. $2 is the command that runs the guest binary; the
# test's output goes to $3.
set -euo pipefail
test_binary=$1
runner=$2
out=$3
pointer=${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}
work=$(mktemp -d)
mkfifo "$work/commands"
: > "$out"
$runner "$test_binary" > "$out" 2>&1 < /dev/null &
guest=$!
"$pointer" < "$work/commands" > "$work/pointer.out" 2>&1 &
helper=$!
exec 3> "$work/commands"
trap 'set +e; kill "$guest" "$helper" 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 600); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
press="button 272 1;button 272 0"
n=1
for actions in "move 955 535;move 960 540" "$press" "wheel 0 1" "$press" "$press" "move 800 540;$press" "move 600 540;$press"; do
    for _ in $(seq 300); do grep -q "^STEP $n\$" "$out" && break; sleep 0.1; done
    grep -q "^STEP $n\$" "$out" || { echo "FAIL: the test never reached step $n"; break; }
    IFS=';' read -ra commands <<< "$actions"
    for command in "${commands[@]}"; do
        echo "$command" >&3
        sleep 0.2
    done
    n=$((n + 1))
done
wait "$guest" || true
cat "$out"
grep -q '^OK' "$out"
