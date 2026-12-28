#!/bin/sh
# Copyright (C) 2026 Darling contributors
# Runs cgs-input-state in a headless sway of its own, with a pointer and a keyboard on the seat. $VIRTUAL_KEYBOARD and
# $VIRTUAL_POINTER are built tests/virtual-keyboard-keys.c and tests/wayland-virtual-pointer.c.
# Usage: cgs-input-state.sh <command that runs cgs-input-state>
set -eu
: "${VIRTUAL_KEYBOARD:?}" "${VIRTUAL_POINTER:?}"
work=$(mktemp -d)
sway= keyboard= pointer=
cleanup() {
    exec 3>&-
    for pid in $keyboard $pointer $sway; do kill "$pid" 2>/dev/null || true; done
    wait
    case $work in "${TMPDIR:-/tmp}"/*) rm -r -- "$work" ;; esac
}
trap cleanup EXIT
trap 'exit 130' INT TERM
printf 'for_window [app_id=".*"] floating enable\nexec echo $WAYLAND_DISPLAY > %s/display\n' "$work" > "$work/config"
unset DISPLAY WAYLAND_DISPLAY SWAYSOCK I3SOCK
export XDG_RUNTIME_DIR="$work" DARLING_APPKIT_BACKEND=wayland
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman sway -c "$work/config" > "$work/sway.log" 2>&1 &
sway=$!
tries=0
until [ -s "$work/display" ]; do
    tries=$((tries + 1))
    [ $tries -le 100 ] || { cat "$work/sway.log" >&2; exit 2; }
    sleep 0.1
done
WAYLAND_DISPLAY=$(cat "$work/display")
export WAYLAND_DISPLAY
"$VIRTUAL_KEYBOARD" 300 42:1 42:0 w120000 > /dev/null &
keyboard=$!
# The pointer lasts as long as its input.
mkfifo "$work/pointer"
"$VIRTUAL_POINTER" < "$work/pointer" > /dev/null &
pointer=$!
exec 3> "$work/pointer"
sleep 1
"$@"
