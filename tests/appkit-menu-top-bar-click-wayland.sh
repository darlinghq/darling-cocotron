#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Drives tests/appkit-menu-top-bar-click.m on a headless sway compositor with a virtual pointer and wtype. Usage:
#   appkit-menu-top-bar-click-wayland.sh <command that runs "appkit-menu-top-bar-click <seconds>">
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment. The command is run a second
# time with the argument "other" appended, as another program. Needs swaymsg, wtype, SWAYSOCK and WAYLAND_DISPLAY for
# the compositor, and VIRTUAL_POINTER, the path of a built tests/wayland-virtual-pointer.c. The output is 1920x1080
# at scale 1.
set -u
pointer=${VIRTUAL_POINTER:?path of the built wayland-virtual-pointer helper}
work=$(mktemp -d)
out=$work/out vpout=$work/pointer
mkfifo "$work/fifo"
"$pointer" < "$work/fifo" > "$vpout" 2>&1 &
vp=$!
exec 3> "$work/fifo"
# A keyboard held for the whole run: the seat has the capability, and the focus is reported.
wtype -k Shift_L -s 120000 -k Shift_L &
keyboard=$!
other= pid=
trap 'exec 3>&-; kill $pid $other $keyboard $vp 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do grep -q '^READY' "$vpout" && break; sleep 0.1; done
grep -q '^READY' "$vpout" || { echo "FAIL: no virtual pointer"; cat "$vpout"; exit 1; }

"$@" other > "$work/other" 2>&1 < /dev/null &
other=$!
for _ in $(seq 1200); do grep -q '^READY' "$work/other" && break; sleep 0.1; done
grep -q '^READY' "$work/other" || { echo "FAIL: the other program never became ready"; cat "$work/other"; exit 1; }
sleep 1
swaymsg -q '[title="top-bar-click-other"] floating enable, move position 1400 600'
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
for _ in $(seq 1200); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
sleep 2
read -r _ title_x title_y < <(grep '^TITLE ' "$out")
other_point="1600 800"

# A press of 120 ms, as of a hand.
move() { echo "move $1 $2" >&3; sleep 0.2; }
click() { move "$1" "$2"; echo "button 272 1" >&3; sleep 0.12; echo "button 272 0" >&3; sleep 0.3; }
click_title() { click $((title_x + 20)) $title_y; }
count() { grep -c "^$1" "$out"; }
wait_count() { # line prefix, count
    for _ in $(seq 50); do [ "$(count "$1")" -ge "$2" ] && return 0; sleep 0.1; done
    return 1
}
status=0
expect() { # description, exit status of the condition
    if [ "$2" = 0 ]; then echo "PASS: $1"; else echo "FAIL: $1"; status=1; fi
}
# The rows of the menu under the title, and the submenu to the right of the second one.
item="$((title_x + 34)) $((title_y + 25))"
sub="$((title_x + 34)) $((title_y + 43))"
deep="$((title_x + 142)) $((title_y + 43))"

click_title
wait_count 'TRACKING 1' 1; expect "a click on the title opens the menu" $?
sleep 0.6
click $item
wait_count 'ACTION Item' 1; expect "a click on an item sends its action" $?
sleep 0.6

click_title
wait_count 'TRACKING 1' 2; expect "the menu opens again" $?
sleep 0.6
move $sub
sleep 0.3
move $((title_x + 35)) $((title_y + 43))
sleep 0.8
click $deep
wait_count 'ACTION Deep' 1; expect "a click on a submenu item sends its action" $?
sleep 0.6

click_title
wait_count 'TRACKING 1' 3; expect "the menu opens a third time" $?
sleep 0.6
click 1000 900
wait_count 'TRACKING 0' 3; expect "a click on the desktop closes the menu" $?
sleep 1
click_title
wait_count 'TRACKING 1' 4; expect "the menu opens after that" $?
sleep 0.6
click $item
wait_count 'ACTION Item' 2; expect "and its item is chosen" $?
sleep 0.6
! grep -q '^RESIGNED' "$out"; expect "the application never resigned active" $?

click_title
wait_count 'TRACKING 1' 5; expect "the menu opens before the other program is clicked" $?
sleep 0.6
click $other_point
wait_count 'TRACKING 0' 5; expect "a click on another program's window closes the menu" $?
wait_count 'RESIGNED' 1; expect "and the application resigns active" $?

[ $status = 0 ] || { echo "--- test output:"; cat "$out"; }
exit $status
