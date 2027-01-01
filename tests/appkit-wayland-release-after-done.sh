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
# $4 is "syncobj" to run the same program against the compositor with explicit synchronization (wp_linux_drm_syncobj_manager_v1
# on a real DRM render node of the host): the compositor signals the release point of a buffer where it would have sent
# wl_buffer.release and sends no event, so a window has to look at the release points itself, and it must go on presenting
# through resizes and closes. "syncobj-sway" sends the wl_buffer.release event too, a moment after the signal, as sway does.
# Both print SKIP when the host has no render node. "syncobj-never" accepts the points and signals none (the window must not
# crash, it only stops showing new frames). "reject-dmabuf" refuses every dma-buf import as Hyprland does (a rejected
# create_immed also deletes the wl_buffer): the window has to present with wl_shm buffers and stay connected; it prints SKIP
# when the window never tried a dma-buf, i.e. the host cannot export them. "covered" sends no frame callback, as a
# compositor does for a window that is hidden behind its own subsurface: every new size must reach it all the same.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
test_binary=$1
runner=$2
out=$3
mode=${4:-}
work=$(mktemp -d)
server=
guest=
trap 'set +e; [ -z "$server" ] || kill "$server" 2>/dev/null; [ -z "$guest" ] || kill "$guest" 2>/dev/null; rm -rf "$work"' EXIT
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
dmabuf_xml="$here/../CoreGraphics/WaylandSupport/protocols/linux-dmabuf-v1.xml"
syncobj_xml="$here/../CoreGraphics/WaylandSupport/protocols/linux-drm-syncobj-v1.xml"
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server-protocol.h"
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server.c"
wayland-scanner server-header "$dmabuf_xml" "$work/linux-dmabuf-v1-server-protocol.h"
wayland-scanner private-code "$dmabuf_xml" "$work/linux-dmabuf-v1-server.c"
wayland-scanner server-header "$syncobj_xml" "$work/linux-drm-syncobj-v1-server-protocol.h"
wayland-scanner private-code "$syncobj_xml" "$work/linux-drm-syncobj-v1-server.c"
cc -Wall -I"$work" -o "$work/server" "$here/wayland-release-after-done-server.c" "$work/xdg-shell-server.c" \
    "$work/linux-dmabuf-v1-server.c" "$work/linux-drm-syncobj-v1-server.c" -lwayland-server
# A Wayland socket path is limited to 107 bytes: keep TMPDIR short.
mkdir -m 700 "$work/run"
XDG_RUNTIME_DIR="$work/run" "$work/server" test-wayland-1 $mode > "$work/server.out" 2>&1 &
server=$!
for _ in $(seq 50); do grep -q '^LISTENING' "$work/server.out" && break; sleep 0.1; done
grep -q '^LISTENING' "$work/server.out" || { echo "FAIL: the test compositor did not start"; cat "$work/server.out"; exit 1; }
if grep -q '^NOSYNCOBJ' "$work/server.out"; then
    echo "SKIP: $(grep '^NOSYNCOBJ' "$work/server.out")"
    exit 0
fi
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
if [ "$mode" = reject-dmabuf ]; then
    read -r _ rejected pairs < <(grep '^REJECTED ' "$work/server.out") || {
        echo "FAIL: the compositor did not report its rejections"
        exit 1
    }
    if [ "$rejected" -lt 1 ]; then
        echo "SKIP: the window never asked for a dma-buf, so the compositor had nothing to reject"
        exit 0
    fi
    # A refused (format, modifier) pair must not be asked for again.
    if [ "$rejected" -gt "$pairs" ]; then
        echo "FAIL: the compositor rejected $rejected dma-buf imports for $pairs advertised format pairs; the window asks again for a refused pair"
        exit 1
    fi
    if ! grep -q '^BUFFER [0-9]* [0-9]* shm ' "$work/server.out"; then
        echo "FAIL: the compositor rejected $rejected dma-buf imports and the window presented no wl_shm buffer"
        exit 1
    fi
    echo "PASS: $rejected dma-buf imports were rejected and the window presented with wl_shm buffers"
elif [ "$mode" != covered ] && ! grep -q '^BUFFER [0-9]* [0-9]* dmabuf ' "$work/server.out"; then
    echo "SKIP: the window shared no dma-bufs, so the window never took the path under test"
    exit 0
fi
if [ "$mode" = syncobj-never ]; then
    echo "PASS: the window ended without a failure while no release point was signalled"
    exit 0
fi
# The window is 450 wide with a 6 point frame on each side when the compositor does not draw it.
if awk '$1 == "BUFFER" && $2 >= 450 { found = 1 } END { exit !found }' "$work/server.out"; then
    echo "PASS: the compositor saw a buffer of the window's new size"
else
    echo "FAIL: the compositor never saw a buffer of the window's new size; the window stopped presenting"
    exit 1
fi
# Each resize of the program has to show in the compositor soon: the program draws nothing after it.
while read -r _ width asked; do
    if ! awk -v w="$width" -v t="$asked" '$1 == "BUFFER" && $2 >= w && $2 < w + 20 && $5 >= t { print $5 - t; found = 1; exit }
                                          END { exit !found }' "$work/server.out" > "$work/delay"; then
        echo "FAIL: the compositor never saw a buffer for a window $width wide"
        exit 1
    fi
    if [ "$(cat "$work/delay")" -gt 250 ]; then
        echo "FAIL: the buffer for a window $width wide came $(cat "$work/delay") ms after the resize; the window was stuck until it was drawn again"
        exit 1
    fi
done < <(grep '^RESIZE ' "$out")
echo "PASS: every resize reached the compositor within 250 ms"
# Without frame callbacks nothing but a new size is presented.
if [ "$mode" = covered ]; then exit 0; fi
# Every window that was drawn for 300 ms and closed has to present all along (a healthy one commits about ten times).
while read -r _ opened closed; do
    commits=$(awk -v a="$opened" -v b="$closed" '$1 == "BUFFER" && $2 < 400 && $5 >= a && $5 <= b { n++ } END { print n + 0 }' "$work/server.out")
    if [ "$commits" -lt 4 ]; then
        echo "FAIL: a window that was drawn for $((closed - opened)) ms before it was closed presented $commits times"
        exit 1
    fi
done < <(grep '^WINDOW ' "$out")
echo "PASS: every window that was closed presented while it was open"
case "$mode" in
syncobj | syncobj-sway)
    read -r _ commits signals unsignalled < <(grep '^SYNCOBJ ' "$work/server.out") || {
        echo "FAIL: the compositor did not report its explicit sync counts"
        exit 1
    }
    if [ "${commits:-0}" -eq 0 ]; then
        echo "FAIL: the compositor offered explicit sync and a render node, but the window committed no release point"
        exit 1
    fi
    echo "PASS: $commits commits with release points, $signals release points signalled"
    if [ "${unsignalled:-0}" -ne 0 ]; then
        echo "FAIL: $unsignalled commits arrived with an acquire point that was not signalled"
        exit 1
    fi
    ;;
esac
