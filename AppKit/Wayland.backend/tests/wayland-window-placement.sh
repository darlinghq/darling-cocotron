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
#                  again when the program moves it, and not when it only resizes with its top or bottom edge kept
#   no-plasma      a compositor without the plasma shell (a compositor that places windows itself): no position
#                  is sent and the windows work
#   plasma-origin  as plasma, with the output at the origin of the layout
#   subsurface     a compositor with subsurfaces and no way to place toplevels, and a program with windows that belong
#                  to another one (a child window above and below its owner, a floating panel): they are subsurfaces of
#                  the owner at their exact offsets (the owner's content at 100,100, the child's at 300,200: the child's
#                  frame starts 194,66 from the owner's surface), stacked above and below as asked, and the owner is the
#                  only toplevel; moving the child sends a new offset
#   owned-plasma   the same program with the plasma shell: every window is a toplevel told where it is, no subsurface
#   owned-no-subcompositor  no subcompositor and no placement: the windows are toplevels the compositor places
#   dark-frame     the command runs tests/appkit-window-dark-frame.m: the window asks for a dark palette of the compositor's
#                  frame while its appearance is dark, and releases the request when it is light again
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
wayland-scanner server-header "$xmls/server-decoration-palette.xml" "$work/server-decoration-palette-server-protocol.h"
wayland-scanner private-code "$xmls/server-decoration-palette.xml" "$work/server-decoration-palette.c"
# The request tables use one do-nothing handler for requests of different signatures.
cc -Wall -Wno-incompatible-pointer-types -I"$work" -o "$work/server" "$here/plasma-position-server.c" \
    "$work/xdg-shell.c" "$work/xdg-decoration.c" "$work/plasma-shell.c" "$work/server-decoration-palette.c" \
    $(pkg-config --cflags --libs wayland-server) || exit 2

server_args=()
mode=placement
case "$scenario" in
plasma) server_args=(output 1920 -100) ;;
plasma-origin) ;;
subsurface) mode=owned; server_args=(no-plasma output 1920 -100) ;;
owned-plasma) mode=owned; server_args=(output 1920 -100) ;;
owned-no-subcompositor) mode=owned; server_args=(no-plasma no-subcompositor output 1920 -100) ;;
no-plasma) server_args=(no-plasma output 1920 -100) ;;
dark-frame) mode=dark-frame ;;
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

if [ "$mode" = dark-frame ]; then
    # The palette is the path of KDE's dark colour scheme on the host: one of our own is found first.
    mkdir -p "$work/share/color-schemes"
    : > "$work/share/color-schemes/BreezeDark.colors"
    export XDG_DATA_DIRS="$work/share:/usr/share"
    env DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$sock" "$@" 0.5 > "$guest_out" 2>&1 < /dev/null
    got=$(grep '^PALETTE' "$server_out" | sed "s,^PALETTE dark-frame-,,;s,$work/share/color-schemes/BreezeDark.colors,BreezeDark," | tr '\n' ';')
    want='light BreezeDark;dark -;light-again BreezeDark;application-dark -;own-light BreezeDark;hidden -;hidden BreezeDark;'
    case "$got" in
    "$want"*'new BreezeDark;'*) echo "PASS: the palettes follow the appearance" ;;
    *) echo "FAIL: palettes: $got"; cat "$guest_out"; exit 1 ;;
    esac
    exit 0
fi

env DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$sock" "$@" "$mode" 12 > "$guest_out" 2>&1 < /dev/null &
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
if [ "$mode" = owned ]; then
    wait_for "$guest_out" '^CROSSED' || fail "the program never got to the crossing"
else
    wait_for "$guest_out" '^GROWN' || fail "the program never got to the resizes"
fi
sleep 1.5
subsurfaces() { grep '^SUBSURFACE own-a ' "$server_out"; }
case "$scenario" in
subsurface)
    # The owner is shown by the compositor's decoration, so its surface is its content; a window attached to it draws its
    # own frame (6 points of border, a title bar of 28), so its surface is that much larger and starts that far up and left
    # of its content. The offsets are in the owner's surface, the sizes those of the windows' buffers.
    expect "child above" '^SUBSURFACE own-a 194 66 162x120 above$' "$(subsurfaces | grep ' 162x120 ' | sed -n 1p)"
    expect "child above after the move" '^SUBSURFACE own-a 214 96 162x120 above$' "$(subsurfaces | grep ' 162x120 ' | tail -1)"
    expect "child below" '^SUBSURFACE own-a 24 16 92x90 below$' "$(subsurfaces | grep ' 92x90 ' | tail -1)"
    expect "floating panel" '^SUBSURFACE own-a 44 16 112x100 above$' "$(subsurfaces | grep ' 112x100 ' | tail -1)"
    # A window that reaches past its owner is a toplevel of its own, stacked with its owner (set_parent); so is a window that
    # was attached and is moved past the owner's edge, with a new surface (so no subsurface is made for it before the move
    # only: the lines above are from before it).
    expect "the toplevels" '^TOPLEVEL own-a TOPLEVEL child-outside TOPLEVEL child-above$' "$(grep '^TOPLEVEL' "$server_out" | tr '\n' ' ' | sed 's/ $//')"
    expect "the window outside is related to its owner" '^PARENT child-outside own-a$' "$(grep '^PARENT child-outside' "$server_out" | head -1)"
    expect "the window moved outside is related to its owner" '^PARENT child-above own-a$' "$(grep '^PARENT child-above' "$server_out" | head -1)"
    [ -z "$(grep '^POSITION' "$server_out")" ] && echo "PASS: no plasma position" || fail "a plasma position was sent"
    ;;
owned-plasma)
    [ -z "$(subsurfaces)" ] && echo "PASS: no subsurface with the plasma shell" || fail "a subsurface was made with the plasma shell"
    for title in child-above child-below panel; do
        grep -q "^TOPLEVEL $title\$" "$server_out" && echo "PASS: $title is a toplevel" || fail "$title is not a toplevel"
    done
    expect "child above is told where it is" '^2220 100$' "$(positions child-above | sed -n 1p)"
    ;;
owned-no-subcompositor)
    [ -z "$(subsurfaces)" ] && echo "PASS: no subsurface without a subcompositor" || fail "a subsurface was made"
    for title in child-above child-below panel; do
        grep -q "^TOPLEVEL $title\$" "$server_out" && echo "PASS: $title is a toplevel" || fail "$title is not a toplevel"
    done
    ;;
*)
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
    expect "place-b is not moved by resizes that keep its top or bottom edge" '^1$' "$(positions place-b | wc -l)"
fi
;;
esac
kill -0 "$server_pid" 2>/dev/null || fail "the compositor exited (protocol error?)"
grep -qi "error" "$server_out" && { fail "compositor reported an error"; grep -i error "$server_out"; }
[ $status = 0 ] || { echo "--- the program:"; cat "$guest_out"; echo "--- the compositor:"; cat "$server_out"; }
exit $status
