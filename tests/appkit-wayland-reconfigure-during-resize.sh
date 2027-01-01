#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Marco Rolappe
# Runs tests/appkit-wayland-reconfigure-during-resize.m ($1) against a small test compositor (wayland-reconfigure-server.c)
# that configures the sizes the program asks for and reports whether each committed buffer is drawn in its right half. No
# buffer may be empty there. $2 is the command that runs the guest binary; it has to give the program the
# DARLING_APPKIT_BACKEND, WAYLAND_DISPLAY and XDG_RUNTIME_DIR this script exports. The test's output goes to $3. Needs cc,
# wayland-scanner, wayland-protocols and the libwayland server library.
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
cc -Wall -I"$work" -o "$work/server" "$here/wayland-reconfigure-server.c" "$work/xdg-shell-server.c" -lwayland-server
# A Wayland socket path is limited to 107 bytes: keep TMPDIR short.
mkdir -m 700 "$work/run"
XDG_RUNTIME_DIR="$work/run" "$work/server" test-wayland-1 > "$work/server.out" 2>&1 &
server=$!
for _ in $(seq 50); do grep -q '^LISTENING' "$work/server.out" && break; sleep 0.1; done
grep -q '^LISTENING' "$work/server.out" || { echo "FAIL: the test compositor did not start"; cat "$work/server.out"; exit 1; }
export DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$work/run/test-wayland-1" XDG_RUNTIME_DIR="$work/run"
: > "$out"
status=0
$runner "$test_binary" > "$out" 2>&1 < /dev/null || status=1
cat "$out"
if grep -q '^SKIP' "$out"; then exit 0; fi
cat "$work/server.out"
[ "$status" = 0 ] && grep -q '^PASS$' "$out" || { echo "FAIL: the program failed"; exit 1; }
grep -q '^BUFFER 600 300 DRAWN' "$work/server.out" || { echo "FAIL: the compositor never saw the window drawn at the last size"; exit 1; }
! grep -q ' BLANK$' "$work/server.out" || { echo "FAIL: a buffer was committed before the window had drawn it"; exit 1; }
echo "PASS: every committed buffer was drawn"
