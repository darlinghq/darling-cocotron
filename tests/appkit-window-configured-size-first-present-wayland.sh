#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling Developers
# Runs tests/appkit-window-configured-size-first-present.m ($1) against wayland-suspended-server configuring 1000x600
# maximized (maximized-release: every buffer is released, so that each one is looked at), and checks that no committed
# buffer had the red of a stale layout. $2 is the command that runs the
# guest binary; it has to give the program the DARLING_APPKIT_BACKEND, WAYLAND_DISPLAY and XDG_RUNTIME_DIR this script
# exports. The test's output goes to $3. Needs cc, wayland-scanner, wayland-protocols and the libwayland server library.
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
XDG_RUNTIME_DIR="$work/run" "$work/server" test-wayland-1 1000 600 maximized-release > "$work/server.out" 2>&1 &
server=$!
for _ in $(seq 50); do grep -q '^LISTENING' "$work/server.out" && break; sleep 0.1; done
grep -q '^LISTENING' "$work/server.out" || { echo "FAIL: the test compositor did not start"; exit 1; }
export DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$work/run/test-wayland-1" XDG_RUNTIME_DIR="$work/run"
status=0
$runner "$test_binary" > "$out" 2>&1 < /dev/null || status=1
cat "$out"
grep -E '^(CONFIGURED|COMMIT|RED)' "$work/server.out" | sed 's/^/INFO: server: /' || true
grep -q '^PASS$' "$out" || { echo "FAIL: the program failed"; status=1; }
grep -q '^COMMIT 1000 600$' "$work/server.out" || { echo "FAIL: no buffer of the configured size was committed"; status=1; }
red=$(grep -c '^RED 1000 600$' "$work/server.out" || true)
if [ "$red" = 0 ]; then echo "PASS: no buffer of the configured size showed the old layout"
else echo "FAIL: $red buffers of the configured size showed the old layout"; status=1; fi
exit $status
