#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
# Runs tests/appkit-window-forced-size-wayland.m ($1) against wayland-suspended-server in its forced-size mode: the
# compositor configures the window 1000x600 maximized, fullscreen and without a state (maximized also unmaximizes
# after the first commit of that size; "sequence" goes through fullscreen first), and the surface sizes the guest commits are checked too. $2
# is the command that runs the guest binary; it has to give the program the DARLING_APPKIT_BACKEND, WAYLAND_DISPLAY
# and XDG_RUNTIME_DIR this script exports. The test's output goes to $3 as <mode>: lines. Needs cc, wayland-scanner,
# wayland-protocols and the libwayland server library.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
test_binary=$1
runner=$2
out=$3
work=$(mktemp -d)
server=
trap 'set +e; [ -z "$server" ] || kill "$server" 2>/dev/null; rm -rf "$work"' EXIT
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server-protocol.h"
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server.c"
cc -Wall -I"$work" -o "$work/server" "$here/wayland-suspended-server.c" "$work/xdg-shell-server.c" -lwayland-server
mkdir -m 700 "$work/run"
: > "$out"
status=0
for mode in maximized maximized-setframe sequence fullscreen borderless plain resizable; do
    servermode=$mode; [ "$mode" != resizable ] || servermode=plain; [ "$mode" != borderless ] || servermode=fullscreen; [ "$mode" != maximized-setframe ] || servermode=maximized-stay
    XDG_RUNTIME_DIR="$work/run" "$work/server" test-wayland-1 1000 600 "$servermode" > "$work/server.out" 2>&1 &
    server=$!
    for _ in $(seq 50); do grep -q '^LISTENING' "$work/server.out" && break; sleep 0.1; done
    grep -q '^LISTENING' "$work/server.out" || { echo "FAIL: the test compositor did not start"; exit 1; }
    export DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$work/run/test-wayland-1" XDG_RUNTIME_DIR="$work/run"
    echo "== $mode" >> "$out"
    $runner "$test_binary" "$mode" >> "$out" 2>&1 < /dev/null || status=1
    "$here/appkit-window-forced-size-wayland-commits.sh" "$mode" "$work/server.out" >> "$out" || status=1
    kill "$server" 2>/dev/null || true
    wait "$server" 2>/dev/null || true
    server=
done
cat "$out"
exit $status
