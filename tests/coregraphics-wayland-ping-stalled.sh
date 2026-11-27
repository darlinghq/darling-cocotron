#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling Developers
#
# Verifies that CGSConnectionWayland answers xdg_wm_base.ping on its dedicated queue while the
# main thread is blocked, that child proxies keep their events on the default queue, and that
# AppKit + CoreGraphics bind only a single xdg_wm_base.
# Usage: coregraphics-wayland-ping-stalled.sh <command that runs coregraphics-wayland-ping-stalled>
set -u
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
work=$(mktemp -d)
server_pid=
cleanup() { [ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT INT TERM

for tool in wayland-scanner pkg-config cc; do
    command -v "$tool" >/dev/null || { echo "SKIP: need $tool" >&2; exit 0; }
done
pkg-config --exists wayland-protocols wayland-server || { echo "SKIP: need wayland-protocols and wayland-server" >&2; exit 0; }
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server.h" || exit 2
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell.c" || exit 2
cc -Wall -Wextra -Werror -I"$work" -o "$work/server" \
    "$here/coregraphics-wayland-ping-stalled-server.c" "$work/xdg-shell.c" \
    $(pkg-config --cflags --libs wayland-server) || exit 2

expected="SUMMARY wm_bases=1 pong_while_stalled=1 ack_during_stall=0 ack_after_unblock=1 popup_ack=1"
run_phase() {
    local tag=$1; shift
    rm -rf "$work/run" "$work/sync" "$work/server.log" "$work/probe.out"
    mkdir -m 700 "$work/run" "$work/sync"
    XDG_RUNTIME_DIR="$work/run" "$work/server" "$work/sync" > "$work/server.log" 2>&1 &
    server_pid=$!
    for _ in $(seq 50); do grep -q '^READY ' "$work/server.log" && break; sleep 0.1; done
    grep -q '^READY ' "$work/server.log" || { echo "FAIL: server ($tag) did not start"; cat "$work/server.log"; exit 1; }
    local socket
    socket=$(sed -n 's/^READY //p' "$work/server.log")
    env WAYLAND_DISPLAY="$work/run/$socket" XDG_RUNTIME_DIR="$work/run" DARLING_APPKIT_BACKEND=wayland \
        "$@" > "$work/probe.out" 2>&1 < /dev/null
    local probe_status=$?
    : > "$work/sync/done"
    wait "$server_pid"
    local server_status=$?
    server_pid=
    grep '^\(PASS\|FAIL\|SKIP\)' "$work/probe.out"
    grep -q '^SKIP' "$work/probe.out" && return 0
    if [ "$probe_status" -ne 0 ] || [ "$server_status" -ne 0 ] ||
       ! grep -qxF "$expected" "$work/server.log" || ! grep -qx 'RESULT failures=0' "$work/probe.out"; then
        echo "FAIL ($tag): probe_status=$probe_status server_status=$server_status"
        cat "$work/probe.out"; cat "$work/server.log"; exit 1
    fi
}
run_phase cg "$@" "${GUEST_PATH_PREFIX:-}$work/sync"
run_phase appkit "$@" "${GUEST_PATH_PREFIX:-}$work/sync" --appkit
echo "RESULT failures=0"
