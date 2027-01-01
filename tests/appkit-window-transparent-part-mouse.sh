#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# Drives tests/appkit-window-transparent-part-mouse.m on a KWin of its own with KWin's fake input: $FAKE_INPUT is the built
# helper tests/kwin-fake-input.c. $WAYLAND_DISPLAY and $XDG_RUNTIME_DIR must name that KWin, which was started with
# KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 and has one output of 1920x1080 points or more. Run it at scale 1 and 2. Usage:
#   appkit-window-transparent-part-mouse.sh <command that runs appkit-window-transparent-part-mouse>
set -u
coproc input { "${FAKE_INPUT:?path of the built kwin-fake-input helper}"; }
read -r -t 10 ready <&"${input[0]}" && [ "$ready" = READY ] || { echo "FAIL: no fake input"; exit 1; }
send() {
    for command in "$@"; do
        echo "$command" >&"${input[1]}"
        read -r -t 10 _ <&"${input[0]}"
    done
}
while read -r what x y; do
    case $what in
        CLICK) send "abs $x $y" "button 272 1" "button 272 0" ;;
        PRESS) send "abs $x $y" "button 272 1" ;;
        MOVE) send "abs $x $y" ;;
        RELEASE) send "button 272 0" ;;
        *) echo "$what $x $y"; result=$what ;;
    esac
done < <("$@" < /dev/null 2> /dev/null)
[ "${result:-}" = ALL ]
