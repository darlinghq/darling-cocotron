#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Runs cgl-window-subsurface-shown.m (an ordinary window with blue contents, drawn once, and a GL context that swaps red into the whole
# window) on a private headless sway, takes a screenshot at the stage the program announces and checks that the window is red
# (cgl-window-subsurface-shown-pixels.py). Needs sway, grim, magick and python3.
#   cgl-window-subsurface-shown-wayland.sh <runner> <guest binary> [output scale]
# <runner> runs a guest command (for example "darling shell"); the guest binary is the host path of the program built from
# cgl-window-subsurface-shown.m (linked with -framework Foundation -framework CoreGraphics -framework OpenGL).
set -u
runner=${1:-}
binary=${2:-}
scale=${3:-1}
[ -n "$runner" ] && [ -n "$binary" ] || { echo "usage: $0 <runner> <guest binary> [output scale]" >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
guest_root=${GUEST_ROOT:-/Volumes/SystemRoot}
# A Wayland socket path is limited to 107 bytes: keep the directory short.
work=$(mktemp -d)
sway_pid=
guest_pid=
cleanup() {
    [ -n "$guest_pid" ] && kill "$guest_pid" 2>/dev/null
    [ -n "$sway_pid" ] && kill "$sway_pid" 2>/dev/null
    wait 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT INT TERM
for tool in sway swaymsg grim magick python3; do
    command -v "$tool" >/dev/null || { echo "need $tool" >&2; exit 2; }
done

mkdir -m 700 "$work/run"
cat > "$work/sway.conf" <<CONF
default_border none
default_floating_border none
for_window [shell=".*"] floating enable, move position 50 50
output * resolution 1920x1080 scale $scale
output * bg #FFFFFF solid_color
CONF
unset DISPLAY WAYLAND_DISPLAY SWAYSOCK I3SOCK
export XDG_RUNTIME_DIR="$work/run" WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
sway -c "$work/sway.conf" > "$work/sway.log" 2>&1 &
sway_pid=$!
socket=
for _ in $(seq 100); do
    socket=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-*' | head -n 1)
    [ -n "$socket" ] && [ -n "$(ls "$XDG_RUNTIME_DIR"/sway-ipc.*.sock 2>/dev/null)" ] && break
    sleep 0.1
done
[ -n "$socket" ] || { cat "$work/sway.log"; echo "sway did not start" >&2; exit 2; }
export WAYLAND_DISPLAY="$socket" SWAYSOCK=$(ls "$XDG_RUNTIME_DIR"/sway-ipc.*.sock)
mkdir "$work/cap"

$runner env WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
    "$guest_root$binary" > "$work/guest.out" 2>&1 < /dev/null &
guest_pid=$!

status=0
for stage in 1; do
    for _ in $(seq 400); do
        grep -q "^STAGE $stage[[:space:]]*\$" "$work/guest.out" && break
        sleep 0.1
    done
    if ! grep -q "^STAGE $stage[[:space:]]*\$" "$work/guest.out"; then
        tail -n 5 "$work/guest.out"
        echo "FAIL: the program did not reach stage $stage"; status=1; break
    fi
    sleep 0.5
    grim "$work/cap/$stage.png"
done
wait "$guest_pid"
guest_status=$?
grep -E '^(FAIL|RESULT)' "$work/guest.out"
[ "$guest_status" = 0 ] || { echo "FAIL: the program's own checks (status $guest_status)"; status=1; }
if [ "$status" = 0 ]; then
    python3 -I "$here/cgl-window-subsurface-shown-pixels.py" "$work/cap" || status=1
fi
[ "$status" = 0 ] && echo PASS || echo FAIL
exit "$status"
