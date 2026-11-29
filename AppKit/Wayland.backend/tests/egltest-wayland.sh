#!/bin/bash
# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Runs egltest.m on a private headless sway, takes a screenshot at each stage it announces ("STAGE <n>") and checks the colours
# in them (check-egl-pixels.py). The fixture has a second small window, the anchor, which a GL view moves into at stage 8; a
# compositor that places both windows in the middle of the output would put it over the window's content (over the sub-window at
# stage 2, and under the main window at stage 8, where it is not seen), so the anchor is placed in the top left corner.
# Needs sway, swaymsg, grim, magick and python3. Nothing of the running desktop session is used or touched.
#   egltest-wayland.sh <runner> <guest binary> [output scale] [plain|deep]
# Known: in the deep mode stages 13 to 16 often fail. At stage 12 the fixture makes the window 80 points wide and sway
# accepts that, but when the fixture sets the size limits again at stage 13 (the size it asks for is 440) sway answers with
# a configure that makes the window 114 points wide, which the window takes over the size the application chose, so the
# window stays narrow and the views of the later stages are not in it.
# <runner> runs a guest command (for example "darling shell"); the guest binary is the host path of the program built from
# egltest.m (linked with -framework Foundation -framework AppKit -framework OpenGL -framework QuartzCore -framework CoreGraphics
# -framework ApplicationServices). The plain mode has the layer-backed view; with "deep" the OpenGL view and the overlapping
# sub-windows are tested as well.
set -u
runner=${1:-}
binary=${2:-}
scale=${3:-1}
mode=${4:-plain}
[ -n "$runner" ] && [ -n "$binary" ] || { echo "usage: $0 <runner> <guest binary> [output scale] [plain|deep]" >&2; exit 2; }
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
for_window [shell=".*"] floating enable
for_window [title="EGL test anchor"] move position 0 0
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

extra=(LAYER_TEST=1)
[ "$mode" = deep ] && extra=(DEEP_TEST=1 LAYER_TEST=1 OPENGL_VIEW_TEST=1)
$runner env DARLING_APPKIT_BACKEND=wayland WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" "${extra[@]}" \
    "$guest_root$binary" > "$work/guest.out" 2>&1 < /dev/null &
guest_pid=$!

seen=0
for _ in $(seq 600); do
    n=$(grep -c '^STAGE' "$work/guest.out" 2>/dev/null); n=${n:-0}
    if [ "$n" -gt "$seen" ]; then
        # the stage is on the screen a moment after the fixture says so
        sleep 0.6
        seen=$n
        grim "$work/cap/$n.png"
    fi
    grep -q '^RESULT' "$work/guest.out" && break
    sleep 0.3
done
wait "$guest_pid"
guest_status=$?
grep -E '^(CHECK FAIL|RESULT)' "$work/guest.out"
status=0
[ "$guest_status" = 0 ] && echo "PASS: the fixture's own checks" || { echo "FAIL: the fixture's own checks (status $guest_status)"; status=1; }
if python3 -I "$here/check-egl-pixels.py" "$work/cap" "$scale" $([ "$mode" = deep ] && echo deep) > "$work/pixels.json" 2> "$work/pixels.err"; then
    echo "PASS: the compositor shows the expected pixels at every stage"
else
    tail -n 3 "$work/pixels.err"; cat "$work/pixels.json"; echo "FAIL: the compositor shows the expected pixels at every stage"; status=1
fi
[ "$status" = 0 ] && echo PASS || echo FAIL
exit "$status"
