#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling Developers
# Runs tests/appkit-wayland-release-after-done.m ($1) against a small test compositor (wayland-release-after-done-server.c) that
# sends the frame callback of a frame 20 ms after its commit and releases the previous buffer 8 ms after the callback, as sway
# does, so that a window that is drawn continuously finds both its buffers held when a frame callback arrives. The window is
# then made larger; the compositor must see a buffer of the new size. $2 is the command that runs the guest binary; it has to
# give the program the DARLING_APPKIT_BACKEND, WAYLAND_DISPLAY and XDG_RUNTIME_DIR this script exports. The test's output goes
# to $3. Prints SKIP when the window shares its pixels as wl_shm buffers (the host cannot export dma-bufs): only a dma-buf
# buffer took the path of the bug. Needs cc, wayland-scanner, wayland-protocols and the libwayland server library.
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
dmabuf_xml="$here/../CoreGraphics/WaylandSupport/protocols/linux-dmabuf-v1.xml"
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server-protocol.h"
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server.c"
wayland-scanner server-header "$dmabuf_xml" "$work/linux-dmabuf-v1-server-protocol.h"
wayland-scanner private-code "$dmabuf_xml" "$work/linux-dmabuf-v1-server.c"
cc -Wall -I"$work" -o "$work/server" "$here/wayland-release-after-done-server.c" "$work/xdg-shell-server.c" \
    "$work/linux-dmabuf-v1-server.c" -lwayland-server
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
if ! grep -q '^BUFFER [0-9]* [0-9]* dmabuf$' "$work/server.out"; then
    echo "SKIP: the window shared no dma-bufs, so the window never took the path under test"
    exit 0
fi
# The window is 450 wide with a 6 point frame on each side when the compositor does not draw it.
if awk '$1 == "BUFFER" && $2 >= 450 { found = 1 } END { exit !found }' "$work/server.out"; then
    echo "PASS: the compositor saw a buffer of the window's new size"
else
    echo "FAIL: the compositor never saw a buffer of the window's new size; the window stopped presenting"
    exit 1
fi
