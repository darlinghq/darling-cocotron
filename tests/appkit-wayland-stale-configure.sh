#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling Developers
# Runs tests/appkit-wayland-stale-configure.m ($1) against a small test compositor (wayland-stale-configure-server.c) that has
# limits on the width of a window: it answers the size limits the program sends when it makes a window that was 80 wide 440 wide
# with a configure for 114 wide, before it has seen anything of the new size, and a buffer for a window 450 wide with a
# configure for 320x250 before the frame callback. The window keeps the size the application chose against the first and
# obeys the second. $2 is the command that runs the guest binary; it has to give the program the DARLING_APPKIT_BACKEND,
# WAYLAND_DISPLAY and XDG_RUNTIME_DIR this script exports. The test's output goes to $3. Needs cc, wayland-scanner,
# wayland-protocols and the libwayland server library.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
test_binary=$1
runner=$2
out=$3
work=$(mktemp -d)
server=
guest=
trap 'set +e; [ -z "$server" ] || kill "$server" 2>/dev/null; [ -z "$guest" ] || kill "$guest" 2>/dev/null; rm -rf "$work"' EXIT
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server-protocol.h"
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server.c"
cc -Wall -I"$work" -o "$work/server" "$here/wayland-stale-configure-server.c" "$work/xdg-shell-server.c" -lwayland-server
# A Wayland socket path is limited to 107 bytes: keep TMPDIR short.
mkdir -m 700 "$work/run"
XDG_RUNTIME_DIR="$work/run" "$work/server" test-wayland-1 > "$work/server.out" 2>&1 &
server=$!
for _ in $(seq 50); do grep -q '^LISTENING' "$work/server.out" && break; sleep 0.1; done
grep -q '^LISTENING' "$work/server.out" || { echo "FAIL: the test compositor did not start"; cat "$work/server.out"; exit 1; }
export DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$work/run/test-wayland-1" XDG_RUNTIME_DIR="$work/run"
: > "$out"
$runner "$test_binary" > "$out" 2>&1 < /dev/null &
guest=$!
wait "$guest" || true
cat "$out"
if grep -q '^SKIP' "$out"; then exit 0; fi
for _ in $(seq 50); do grep -q '^END' "$work/server.out" && break; sleep 0.1; done
cat "$work/server.out"
grep -q '^PASS$' "$out" || { echo "FAIL: the program failed"; exit 1; }
# The compositor saw the window's buffers: the wide one, which was not given up for the configure.
grep -q '^BUFFER 462 ' "$work/server.out" || { echo "FAIL: the compositor never saw a buffer of the size the application chose"; exit 1; }
# The configure with the older size was sent, and the client never went back to that size.
sed -n '/^STALE 342 /,$p' "$work/server.out" > "$work/after"
grep -q '^BUFFER 442 ' "$work/after" || { echo "FAIL: the compositor sent no configure before it saw the 430 wide window"; exit 1; }
if grep -q '^BUFFER 342 ' "$work/after"; then echo "FAIL: the window went back to the older size"; exit 1; fi
echo "PASS: the window kept the size the application chose against a configure for an older state and obeyed the answer to it"
