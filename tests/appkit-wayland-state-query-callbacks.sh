#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling contributors
#
# Drives tests/appkit-wayland-state-query-callbacks.m on a headless sway: runs the input method of wayland-input-method/
# (see its README.md) and changes the size of the output twice. Usage:
#   appkit-wayland-state-query-callbacks.sh <fake-input-method> <command that runs the test>
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment. Needs swaymsg, and SWAYSOCK,
# WAYLAND_DISPLAY and XDG_RUNTIME_DIR for the compositor.
set -u
method=$1; shift
work=$(mktemp -d)
"$method" > "$work/method" 2>&1 < /dev/null &
methodpid=$!
trap 'kill $methodpid 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do grep -q '^ready' "$work/method" && break; sleep 0.1; done
grep -q '^ready' "$work/method" || { echo "SKIP: the compositor has no input method protocol"; exit 0; }
"$@" > "$work/out" 2>&1 < /dev/null &
guest=$!
for _ in $(seq 300); do grep -q '^READY' "$work/out" && break; sleep 0.1; done
sleep 6
output=$(swaymsg -t get_outputs -r | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["name"])')
swaymsg output "$output" resolution 1280x720 > /dev/null
sleep 2
swaymsg output "$output" resolution 1920x1080 > /dev/null
wait $guest
rc=$?
cat "$work/out"
exit $rc
