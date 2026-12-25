#!/bin/bash
# Copyright (C) 2026 Lubos Dolezel
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Runs cgs-window-requested-origin.m (the origin of a CGSNewWindow window that is moved before and after it is shown) on a
# private headless sway. Needs sway.
#   cgs-window-requested-origin.sh <runner> <guest binary>
# <runner> runs a guest command (for example "darling shell"); the guest binary is the host path of the program built from
# cgs-window-requested-origin.m (linked with -framework Foundation -framework CoreGraphics).
set -u
runner=${1:-}
binary=${2:-}
[ -n "$runner" ] && [ -n "$binary" ] || { echo "usage: $0 <runner> <guest binary>" >&2; exit 2; }
guest_root=${GUEST_ROOT:-/Volumes/SystemRoot}
# A Wayland socket path is limited to 107 bytes: keep the directory short.
work=$(mktemp -d)
sway_pid=
cleanup() {
    [ -n "$sway_pid" ] && kill "$sway_pid" 2>/dev/null
    wait 2>/dev/null
    rm -rf "$work"
}
trap cleanup EXIT INT TERM
command -v sway >/dev/null || { echo "need sway" >&2; exit 2; }

mkdir -m 700 "$work/run"
cat > "$work/sway.conf" <<CONF
default_border none
default_floating_border none
for_window [shell=".*"] floating enable, move position 50 50
output * resolution 1920x1080
CONF
unset DISPLAY WAYLAND_DISPLAY SWAYSOCK I3SOCK
export XDG_RUNTIME_DIR="$work/run" WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
sway -c "$work/sway.conf" > "$work/sway.log" 2>&1 &
sway_pid=$!
socket=
for _ in $(seq 100); do
    socket=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-*' | head -n 1)
    [ -n "$socket" ] && break
    sleep 0.1
done
[ -n "$socket" ] || { cat "$work/sway.log"; echo "sway did not start" >&2; exit 2; }

$runner env WAYLAND_DISPLAY="$socket" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" "$guest_root$binary" > "$work/guest.out" 2>&1 < /dev/null
status=$?
grep -E '^(FAIL|RESULT)' "$work/guest.out"
grep -q '^RESULT failures=0$' "$work/guest.out" && [ "$status" = 0 ] && echo PASS || { echo FAIL; exit 1; }
