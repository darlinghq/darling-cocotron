#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2027 Lubos Dolezel
#
# Drives tests/appkit-auxiliary-window-menu.m with real clicks and keys: while the auxiliary window is key, a menu
# opened from the strip in the document window is closed by choosing an item, by Escape and by a click outside, and
# each time the typed text and the key equivalent have to reach the auxiliary window without another click, and the
# window system has to show that window as the focused one. Also with another program in between. Usage:
#   appkit-auxiliary-window-menu.sh x11|wayland <command that runs the guest binary>
# The words "click 300" or "other 300" are appended to the command. x11 needs xdotool, xwininfo and a window manager
# on $DISPLAY. wayland needs swaymsg, python3, a headless sway (SWAYSOCK, WAYLAND_DISPLAY, one output of 1920x1080,
# windows floating, "focus_on_window_activation focus": sway refuses the request for the focus by default),
# VIRTUAL_POINTER (a built tests/wayland-virtual-pointer.c) and VIRTUAL_KEYS (a built
# tests/virtual-keyboard-keys.c); the guest needs DARLING_APPKIT_BACKEND=wayland. The menu bar style is "auto"
# on a desktop without a global menu. SHOTS=<directory> keeps a screenshot of each case.
set -u
backend=$1; shift
work=$(mktemp -d)
pids=()
failures=0
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null; done
    [ -n "${SHOTS:-}" ] && cp "$work/app" "$SHOTS/app"
    rm -rf "$work"
}
trap cleanup EXIT
[ -n "${SHOTS:-}" ] && echo "$work" >"$SHOTS/work"

if [ "$backend" = wayland ]; then
    mkfifo "$work/pointer"
    "$VIRTUAL_POINTER" <"$work/pointer" >/dev/null & pids+=($!)
    exec 3>"$work/pointer"
    # Holds the keyboard capability of the seat for the whole run
    "$VIRTUAL_KEYS" 30 w600000 >/dev/null & pids+=($!)
    click() { echo "$1 $2" >&3; sleep 1; }
    # evdev codes
    press() { local events=() code
        for code; do events+=("$code:1"); done
        for ((i = $#; i > 0; i--)); do events+=("${!i}:0"); done
        "$VIRTUAL_KEYS" 40 "${events[@]}" >/dev/null; sleep 0.6; }
    letter() { case $1 in a) press 30 ;; b) press 48 ;; c) press 46 ;; d) press 32 ;; e) press 18 ;; f) press 33 ;; esac; }
    command_m() { press 125 50; }
    escape() { press 1; }
    place() { swaymsg "[title=\"^$1\$\"] move absolute position $2 $3" >/dev/null; sleep 0.5; }
    # Top left of the window's content
    origin() { swaymsg -t get_tree | python3 -c '
import json, sys
def walk(n):
    if n.get("name") == sys.argv[1] and "window_rect" in n:
        print(n["rect"]["x"] + n["window_rect"]["x"], n["rect"]["y"] + n["window_rect"]["y"])
    for c in n.get("nodes", []) + n.get("floating_nodes", []):
        walk(c)
walk(json.load(sys.stdin))' "$1"; }
    focused() { swaymsg -t get_tree | python3 -c '
import json, sys
def walk(n):
    if n.get("focused"):
        print(n.get("name"))
    for c in n.get("nodes", []) + n.get("floating_nodes", []):
        walk(c)
walk(json.load(sys.stdin))'; }
    shot() { [ -n "${SHOTS:-}" ] && grim "$SHOTS/$1.png"; }
else
    click() { xdotool mousemove "$1" "$2"; sleep 0.3; xdotool mousedown 1; sleep 0.12; xdotool mouseup 1; sleep 1; }
    letter() { xdotool key --delay 50 "$1"; sleep 0.6; }
    command_m() { xdotool key --delay 50 super+m; sleep 0.6; }
    escape() { xdotool key Escape; sleep 0.6; }
    place() { xdotool search --name "^$1\$" windowmove "$2" "$3"; sleep 0.5; }
    origin() { xwininfo -id "$(xdotool search --name "^$1\$" | head -1)" |
        awk '/Absolute upper-left X/ { x = $NF } /Absolute upper-left Y/ { y = $NF } END { print x, y }'; }
    focused() { xdotool getwindowfocus getwindowname; }
    shot() { [ -n "${SHOTS:-}" ] && import -window root "$SHOTS/$1.png"; }
fi

wait_line() {
    for ((n = 0; n < 60; n++)); do grep -q "$1" "$2" && return; sleep 1; done
    echo "FAIL no $1 from the program"; cat "$2"; exit 1
}

"$@" click 300 >"$work/app" 2>/dev/null </dev/null & pids+=($!)
wait_line '^STATE key=Helper' "$work/app"
wait_line '^TITLE' "$work/app"
"$@" other 300 >"$work/other" 2>/dev/null </dev/null & pids+=($!)
wait_line '^OTHER' "$work/other"
sleep 2
place Document 200 300
place Helper 850 300
place Other 850 650

read -r ox oy <<<"$(origin Document)"
read -r _ dx dy <<<"$(grep '^TITLE' "$work/app")"
tx=$((ox + dx)) ty=$((oy + dy))
read -r hx hy <<<"$(origin Helper)"
read -r px py <<<"$(origin Other)"

state() { grep '^STATE' "$work/app" | tail -1; }
marks() { grep -c "^MARK $1\$" "$work/app"; }
check() { # description, condition
    if eval "$2"; then echo "ok   $1"; else echo "FAIL $1: $(state); focused=$(focused)"; failures=$((failures + 1)); fi
}
# keys <case> <letter> <text the auxiliary window's field holds then>
keys() {
    local before
    before=$(marks Helper)
    letter "$2"
    check "$1: the text goes to the auxiliary window" '[[ "$(state)" == *"Helper='"$3"'" ]]'
    command_m
    check "$1: so does the key equivalent" '[ "$(marks Helper)" = $((before + 1)) ]'
    check "$1: the auxiliary window is key and main" '[[ "$(state)" == "STATE key=Helper main=Helper strip=Document active=1 "* ]]'
    check "$1: the window system shows it as focused" '[ "$(focused)" = Helper ]'
    shot "$backend-$4"
}

click $((hx + 160)) $((hy + 100))
open_menu() { click "$tx" "$ty"; }
choose() { click $((tx + 40)) $((ty + 23)); }

open_menu; shot "$backend-menu"; before=$(marks Helper); choose
check "the item reaches the auxiliary window" '[ "$(marks Helper)" = $((before + 1)) ]'
keys "after choosing an item" a a item
open_menu; escape
keys "after Escape" b ab escape
open_menu; click 100 100
keys "after a click outside" c abc outside

click $((px + 60)) $((py + 40))
check "the other program takes over" '[[ "$(state)" == *"active=0 "* ]]'
open_menu; escape
keys "back through the strip" d abcd strip-back
click $((px + 60)) $((py + 40))
click $((hx + 160)) $((hy + 150))
keys "back through the auxiliary window" e abcde helper-back
click $((px + 60)) $((py + 40))
click $((ox + 300)) $((oy + 100))
letter f
check "a click in the document window makes it key" '[[ "$(state)" == "STATE key=Document main=Document strip=Document active=1 Document=f Helper=abcde" ]]'
check "the window system shows it as focused" '[ "$(focused)" = Document ]'

echo "$failures failures"
[ "$failures" = 0 ]
