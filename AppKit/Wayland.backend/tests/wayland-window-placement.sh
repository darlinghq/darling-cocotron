#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-window-placement.m against plasma-position-server.c, a private compositor that reports
# where a client asks its toplevels to be. Usage:
#   wayland-window-placement.sh <scenario> <command that runs the guest binary, such as "darling shell /path/appkit-window-placement">
# The script appends the program's argument (the seconds to run) and sets DARLING_APPKIT_BACKEND=wayland and
# WAYLAND_DISPLAY (an absolute host path) in the command's environment. Scenarios:
#   plasma         the compositor has KDE's plasma shell: every toplevel is told where its top left corner is, in
#                  the compositor's layout (the output lies at 1920,-100 in it, so display 200,100 is 2120,0),
#                  again when the program moves it, and not when it only resizes with its top edge kept
#   no-plasma      a compositor without the plasma shell (a compositor that places windows itself): no position
#                  is sent and the windows work
#   plasma-origin  as plasma, with the output at the origin of the layout
# Needs wayland-scanner, wayland-protocols and a C compiler for wayland-server.
set -u
scenario=$1; shift
here=$(cd "$(dirname "$0")" && pwd)
# A Wayland socket path is limited to 107 bytes: keep the directory short.
work=$(mktemp -d)
server_pid=
guest_pid=
cleanup() {
    [ -n "$guest_pid" ] && kill "$guest_pid" 2>/dev/null
    [ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT INT TERM
for tool in wayland-scanner pkg-config cc; do
    command -v "$tool" >/dev/null || { echo "need $tool" >&2; exit 2; }
done
protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
xmls="$here/../../../CoreGraphics/WaylandSupport/protocols"
wayland-scanner server-header "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell-server-protocol.h"
wayland-scanner private-code "$protocols/stable/xdg-shell/xdg-shell.xml" "$work/xdg-shell.c"
wayland-scanner server-header "$protocols/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml" \
    "$work/xdg-decoration-unstable-v1-server-protocol.h"
wayland-scanner private-code "$protocols/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml" "$work/xdg-decoration.c"
wayland-scanner server-header "$xmls/plasma-shell.xml" "$work/plasma-shell-server-protocol.h"
wayland-scanner private-code "$xmls/plasma-shell.xml" "$work/plasma-shell.c"
# The request tables use one do-nothing handler for requests of different signatures.
cc -Wall -Wno-incompatible-pointer-types -I"$work" -o "$work/server" "$here/plasma-position-server.c" \
    "$work/xdg-shell.c" "$work/xdg-decoration.c" "$work/plasma-shell.c" \
    $(pkg-config --cflags --libs wayland-server) || exit 2

server_args=()
case "$scenario" in
plasma) server_args=(output 1920 -100) ;;
plasma-origin) ;;
no-plasma) server_args=(no-plasma output 1920 -100) ;;
*) echo "unknown scenario $scenario" >&2; exit 2 ;;
esac
mkdir -m 700 "$work/r"
sock="$work/r/w"
server_out="$work/server.out"; guest_out="$work/guest.out"
export XDG_RUNTIME_DIR="$work/r"
"$work/server" w ${server_args[@]+"${server_args[@]}"} > "$server_out" 2>&1 &
server_pid=$!
for _ in $(seq 50); do [ -S "$sock" ] && break; sleep 0.1; done
[ -S "$sock" ] || { echo "FAIL: the compositor did not start"; cat "$server_out"; exit 1; }

env DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$sock" "$@" 12 > "$guest_out" 2>&1 < /dev/null &
guest_pid=$!

wait_for() { # file pattern
    for _ in $(seq 300); do grep -q "$2" "$1" && return 0; sleep 0.1; done
    return 1
}
status=0
fail() { echo "FAIL: $*"; status=1; }
expect() { # what, regex, actual
    if printf '%s\n' "$3" | grep -Eq "$2"; then echo "PASS: $1: $3"
    else fail "$1: got '$3', expected /$2/"; fi
}
positions() { grep "^POSITION $1 " "$server_out" | sed 's/^POSITION [^ ]* //'; }

wait_for "$guest_out" '^SHOWN' || { echo "FAIL: the windows never appeared"; cat "$guest_out" "$server_out"; exit 1; }
wait_for "$guest_out" '^RESIZED' || fail "the program never got to the resize"
sleep 1.5
if [ "$scenario" = no-plasma ]; then
    [ -z "$(grep '^POSITION' "$server_out")" ] && echo "PASS: no position without the plasma shell" ||
        fail "a position was sent without the plasma shell"
    grep -q '^TOPLEVEL place-a$' "$server_out" && grep -q '^TOPLEVEL place-b$' "$server_out" &&
        echo "PASS: both windows were shown" || fail "a window was not shown"
else
    if [ "$scenario" = plasma ]; then ax=2120 ay=0 mx=2240 my=40 bx=2420 by=250
    else ax=200 ay=100 mx=320 my=140 bx=500 by=350; fi
    expect "place-a initial position" "^$ax $ay\$" "$(positions place-a | sed -n 1p)"
    expect "place-a position after the move" "^$mx $my\$" "$(positions place-a | sed -n 2p)"
    expect "place-a position count" '^2$' "$(positions place-a | wc -l)"
    expect "place-b initial position" "^$bx $by\$" "$(positions place-b | sed -n 1p)"
    expect "place-b is not moved by a resize that keeps its top edge" '^1$' "$(positions place-b | wc -l)"
fi
kill -0 "$server_pid" 2>/dev/null || fail "the compositor exited (protocol error?)"
grep -qi "error" "$server_out" && { fail "compositor reported an error"; grep -i error "$server_out"; }
[ $status = 0 ] || { echo "--- the program:"; cat "$guest_out"; echo "--- the compositor:"; cat "$server_out"; }
exit $status
