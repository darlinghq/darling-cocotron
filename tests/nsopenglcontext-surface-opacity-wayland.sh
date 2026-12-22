#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Runs nsopenglcontext-surface-opacity.m (a blue window with a GL context that clears to red with alpha 0, at surface opacity
# 1, 0 and 1 again) on a private headless kwin_wayland, takes a screenshot at each stage the program announces and checks
# them (nsopenglcontext-surface-opacity-pixels.py). KWin blends a client's buffer by its alpha channel unless the buffer's
# format has none, which is what the test needs to tell an opaque surface from a transparent one. Needs kwin_wayland,
# dbus-daemon, spectacle, magick and python3.
#   nsopenglcontext-surface-opacity-wayland.sh <runner> <guest binary>
# <runner> runs a guest command (for example "darling shell"); the guest binary is the host path of the program built from
# nsopenglcontext-surface-opacity.m.
set -u
runner=${1:-}
binary=${2:-}
[ -n "$runner" ] && [ -n "$binary" ] || { echo "usage: $0 <runner> <guest binary>" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
guest_root=${GUEST_ROOT:-/Volumes/SystemRoot}
for tool in kwin_wayland dbus-daemon spectacle magick python3; do
    command -v "$tool" >/dev/null || { echo "need $tool" >&2; exit 2; }
done
# A Wayland socket path is limited to 107 bytes: keep the directory short.
work=$(mktemp -d)
kwin_pid=
bus_pid=
guest_pid=
cleanup() {
    [ -n "$guest_pid" ] && kill "$guest_pid" 2>/dev/null
    [ -n "$kwin_pid" ] && kill "$kwin_pid" 2>/dev/null
    [ -n "$bus_pid" ] && kill "$bus_pid" 2>/dev/null
    wait 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT INT TERM

mkdir -m 700 "$work/run"
unset DISPLAY WAYLAND_DISPLAY
export XDG_RUNTIME_DIR="$work/run"
read -r bus bus_pid < <(dbus-daemon --session --fork --print-address --print-pid | tr '\n' ' ')
export DBUS_SESSION_BUS_ADDRESS=$bus
# The screenshot interface is restricted to some programs unless the checks are off.
KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 kwin_wayland --virtual --no-lockscreen --no-global-shortcuts --socket opacity-wl \
    --width 1024 --height 768 > "$work/kwin.log" 2>&1 < /dev/null &
kwin_pid=$!
for _ in $(seq 100); do [ -S "$XDG_RUNTIME_DIR/opacity-wl" ] && break; sleep 0.1; done
[ -S "$XDG_RUNTIME_DIR/opacity-wl" ] || { cat "$work/kwin.log"; echo "kwin did not start" >&2; exit 2; }
export WAYLAND_DISPLAY=opacity-wl
mkdir "$work/cap"

# the guest's host libraries reach the socket by its full path
$runner env WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/opacity-wl" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" DARLING_APPKIT_BACKEND=wayland \
    "$guest_root$binary" > "$work/guest.out" 2>&1 < /dev/null &
guest_pid=$!

status=0
for stage in 1 2 3; do
    for _ in $(seq 400); do
        grep -q "^STAGE $stage[[:space:]]*\$" "$work/guest.out" && break
        sleep 0.1
    done
    if ! grep -q "^STAGE $stage[[:space:]]*\$" "$work/guest.out"; then
        tail -n 5 "$work/guest.out"
        echo "FAIL: the program did not reach stage $stage"; status=1; break
    fi
    sleep 0.3
    QT_QPA_PLATFORM=wayland timeout 30 spectacle -b -n -f -o "$work/cap/$stage.png" > /dev/null 2>&1
done
wait "$guest_pid"
guest_status=$?
guest_pid=
grep -E '^(FAIL|RESULT)' "$work/guest.out"
[ "$guest_status" = 0 ] || { echo "FAIL: the program's own checks (status $guest_status)"; status=1; }
if [ "$status" = 0 ]; then
    python3 -I "$here/nsopenglcontext-surface-opacity-pixels.py" "$work/cap" || status=1
fi
[ "$status" = 0 ] && echo PASS || echo FAIL
exit "$status"
