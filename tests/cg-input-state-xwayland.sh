#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# Host test: tests/cg-input-state-x11.c against the Xwayland of a sway without a screen, in a runtime folder of its
# own. It drives X clients only: the pointer or the focus going to a Wayland window is not covered. Usage: cg-input-state-xwayland.sh [source tree]   (CC selects the compiler). Needs sway, Xwayland, libX11 and
# libXtst.
set -euo pipefail
S=${1:-$(dirname "$0")/..}
work=$(mktemp -d)
compositor=
cleanup() {
    [ -z "$compositor" ] || { kill "$compositor"; wait "$compositor" || true; }
    rm -f "$work/test" "$work/config" "$work/display" "$work/sway.log" "$work"/wayland-* "$work"/sway-ipc.*
    rmdir "$work" || echo "left: $work"
}
trap cleanup EXIT
"${CC:-cc}" -Wall -Wno-unused-parameter -pthread -o "$work/test" "$S/tests/cg-input-state-x11.c" -lX11 -lXtst
printf 'xwayland force\nexec echo $DISPLAY > %s/display\n' "$work" > "$work/config"
env -u DISPLAY -u WAYLAND_DISPLAY -u SWAYSOCK XDG_RUNTIME_DIR="$work" WLR_BACKENDS=headless \
    WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman sway -c "$work/config" > "$work/sway.log" 2>&1 &
compositor=$!
for _ in $(seq 100); do [ -s "$work/display" ] && break; sleep 0.1; done
[ -s "$work/display" ] || { cat "$work/sway.log"; exit 1; }
DISPLAY=$(cat "$work/display") timeout 60 "$work/test"
