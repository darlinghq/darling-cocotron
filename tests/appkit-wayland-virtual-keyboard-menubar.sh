#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling Developers
#
# Reproduces menu bar disappearance when wtype attaches and removes a virtual keyboard on a headless sway
# seat with no physical keyboard. Starts a private dbus-daemon (so no host global-menu registrar takes the
# menu) and a private headless sway, launches the test binary with the DarlingMenuBarStyle default "screen",
# asserts the menubar exclusive zone (workspace rect.y == 22) before and 1.2 s after wtype exits, and checks
# the guest exits 0 with PASS.
# Usage:
#   appkit-wayland-virtual-keyboard-menubar.sh <guest binary path> <runner...>
# Example:
#   TMPDIR=/path/visible/in/guest appkit-wayland-virtual-keyboard-menubar.sh /Volumes/SystemRoot/path/appkit-wayland-virtual-keyboard-menubar darling shell
set -u
bin=${1:-}
shift || true
[ -n "$bin" ] && [ "$#" -ge 1 ] || { echo "usage: $0 <guest binary> <runner...>" >&2; exit 2; }

for tool in sway swaymsg wtype dbus-daemon python3; do
    command -v "$tool" >/dev/null || { echo "need $tool" >&2; exit 2; }
done

# The menu bar style is read with CFPreferences, which does not see the program's arguments.
domain=$(basename "$bin")
runner=("$@")
work=$(mktemp -d "${TMPDIR:-/tmp}/vkbd-mb.XXXXXX")
sway_pid=
bus_pid=
guest_pid=
cleanup() {
    [ -n "$guest_pid" ] && kill "$guest_pid" 2>/dev/null || true
    [ -n "$sway_pid" ] && kill "$sway_pid" 2>/dev/null || true
    [ -n "$bus_pid" ] && kill "$bus_pid" 2>/dev/null || true
    wait 2>/dev/null || true
    "${runner[@]}" defaults delete "$domain" DarlingMenuBarStyle >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -m 700 "$work/run"
cat > "$work/sway.conf" <<'CONF'
default_border normal
output * resolution 1280x720
CONF

dbus-daemon --session --address="unix:path=$work/bus" --nofork > /dev/null 2>&1 &
bus_pid=$!
for _ in $(seq 50); do [ -S "$work/bus" ] && break; sleep 0.1; done
[ -S "$work/bus" ] || { echo "FAIL: dbus-daemon did not start" >&2; exit 2; }

unset DISPLAY WAYLAND_DISPLAY SWAYSOCK I3SOCK
export XDG_RUNTIME_DIR="$work/run" WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
sway -c "$work/sway.conf" > "$work/sway.log" 2>&1 &
sway_pid=$!
socket=
swaysock=
for _ in $(seq 100); do
    socket=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'wayland-*' -printf '%f\n' | head -n 1)
    swaysock=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -type s -name 'sway-ipc.*.sock' -print | head -n 1)
    [ -n "$socket" ] && [ -n "$swaysock" ] && break
    sleep 0.1
done
[ -n "$socket" ] && [ -n "$swaysock" ] || { cat "$work/sway.log"; echo "FAIL: sway did not start" >&2; exit 2; }
export WAYLAND_DISPLAY="$socket" SWAYSOCK="$swaysock"

workspace_y() {
    local raw
    raw=$(swaymsg -s "$SWAYSOCK" -t get_tree 2>/dev/null) || { echo -1; return; }
    [ -n "$raw" ] || { echo -1; return; }
    printf '%s' "$raw" | python3 -I -c '
import json, sys
try:
    t = json.load(sys.stdin)
except Exception:
    print(-1)
    sys.exit(0)
def contains_title(n, title):
    if n.get("name") == title:
        return True
    return any(contains_title(c, title) for c in n.get("nodes", []) + n.get("floating_nodes", []))
found = None
fallback = None
def walk(n):
    global found, fallback
    if n.get("type") == "workspace":
        y = n.get("rect", {}).get("y", -1)
        if contains_title(n, "vkbd-menubar"):
            found = y
        elif n.get("focused") or fallback is None:
            fallback = y
        return
    for c in n.get("nodes", []):
        walk(c)
walk(t)
print(found if found is not None else (fallback if fallback is not None else -1))
' 2>/dev/null || echo -1
}

env_args=(
    "DBUS_SESSION_BUS_ADDRESS=unix:path=$work/bus"
    "DARLING_APPKIT_BACKEND=wayland"
    "WAYLAND_DISPLAY=$WAYLAND_DISPLAY"
    "XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR"
)
if [ -n "${DYLD_FRAMEWORK_PATH:-}" ]; then
    env_args+=("DYLD_FRAMEWORK_PATH=$DYLD_FRAMEWORK_PATH")
fi
if [ -n "${DYLD_PRINT_LIBRARIES:-}" ]; then
    env_args+=("DYLD_PRINT_LIBRARIES=$DYLD_PRINT_LIBRARIES")
fi

out=$work/guest.out
"$@" defaults write "$domain" DarlingMenuBarStyle screen || { echo "FAIL: defaults write" >&2; exit 2; }
"$@" env "${env_args[@]}" "$bin" > "$out" 2>&1 < /dev/null &
guest_pid=$!

for _ in $(seq 300); do grep -q -E '^(READY|FAIL:)' "$out" && break; sleep 0.1; done
if ! grep -q '^READY$' "$out"; then
    cat "$out"
    echo "FAIL: test did not reach READY"
    exit 1
fi

swaymsg -q -s "$SWAYSOCK" '[title="vkbd-menubar"] focus'
sleep 0.3
y_before=$(workspace_y)
echo "workspace_y_before=$y_before"

wtype_rc=0
wtype -s 300 a || wtype_rc=$?
echo "wtype_rc=$wtype_rc"
sleep 1.2
y_after=$(workspace_y)
echo "workspace_y_after=$y_after"

wait "$guest_pid"
guest_rc=$?
guest_pid=
cat "$out"

status=0
if [ "$wtype_rc" -ne 0 ]; then
    echo "FAIL: wtype exited $wtype_rc"
    status=1
fi
if [ "$y_before" != "22" ]; then
    echo "FAIL: expected menubar exclusive zone (workspace y=22) before wtype, got $y_before"
    status=1
fi
if [ "$y_after" != "22" ]; then
    echo "FAIL: menubar disappeared after wtype exit (workspace y=$y_after, expected 22)"
    status=1
fi
if [ "$guest_rc" -ne 0 ]; then
    echo "FAIL: guest exited $guest_rc"
    status=1
fi
if [ "$status" -eq 0 ]; then
    echo "PASS: menubar stayed mapped after virtual keyboard exit"
fi
exit "$status"
