#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Drives tests/cg-event-post-window-system.m on $DISPLAY and records with xev what a program of the host
# receives. $DISPLAY must be a throwaway X server with XTEST (Xvfb) with nothing else on it: the test types
# and clicks there and changes the keyboard layout. Usage:
#   cg-event-post-window-system-x11.sh <command that runs cg-event-post-window-system>
# for example: cg-event-post-window-system-x11.sh darling shell /path/cg-event-post-window-system
# Needs xev, xmodmap and setxkbmap.
set -u
here=$(dirname "$0")
work=$(mktemp -d)
failed=0
xev_pid=
trap '[ -n "$xev_pid" ] && kill $xev_pid 2>/dev/null; setxkbmap us; rm -rf "$work"' EXIT

fail() { echo "FAIL: $*"; failed=1; }
guest() { "$@" < /dev/null > "$work/out" 2>&1; cat "$work/out"; grep -q "^PASSED" "$work/out" || failed=1; }

# One line for each key, button and motion event xev reports.
events() {
	awk '/^(KeyPress|KeyRelease|ButtonPress|ButtonRelease|MotionNotify) event/ { type = $1 }
		type ~ /^Key/ && /keycode/ { match($0, /keysym 0x[0-9a-f]+, [^)]*/); s = substr($0, RSTART, RLENGTH); sub(/.*, /, "", s); print type, s; type = "" }
		type ~ /^Button/ && /button/ { match($0, /button [0-9]+/); print type, substr($0, RSTART + 7, RLENGTH - 7); type = "" }
		type == "MotionNotify" && /state/ { print type; type = "" }' "$1"
}

# xev first: a server without clients resets itself, and with it the layout.
xev -geometry 300x200+600+100 > "$work/xev" 2>&1 &
xev_pid=$!
sleep 1
setxkbmap de
sleep 1
xmodmap -pke > "$work/keymap"
guest "$@" post 750 200
sleep 1
events "$work/xev" > "$work/got"
{
	echo MotionNotify; echo MotionNotify
	echo ButtonPress 1; echo MotionNotify; echo ButtonRelease 1
	echo MotionNotify
	for button in 3 2 8; do echo ButtonPress $button; echo ButtonRelease $button; done
	# two lines up, one to the right; 25 points down make two steps
	for button in 4 4 7 5 5; do echo ButtonPress $button; echo ButtonRelease $button; done
	echo KeyPress a; echo KeyRelease a
	# shift is pressed around the press and around the release
	for i in Press:A Release:A; do echo KeyPress Shift_L; echo Key${i%:*} ${i#*:}; echo KeyRelease Shift_L; done
	echo KeyPress z; echo KeyRelease z
	echo KeyPress Super_L; echo KeyPress a; echo KeyRelease a; echo KeyRelease Super_L
	echo KeyPress eacute; echo KeyRelease eacute
	echo KeyPress U6F22; echo KeyRelease U6F22
} > "$work/expected"
diff "$work/expected" "$work/got" || fail "xev received something else (< expected, > received)"

guest "$@" hold 750 200
sleep 1
guest "$@" check
sleep 3
xmodmap -pke | diff "$work/keymap" - || fail "the keyboard mapping was not restored"
guest "$@" type 750 200
sleep 1
[ "$(events "$work/xev" | tail -2)" = "$(printf 'KeyPress U6F22\nKeyRelease U6F22')" ] ||
	fail "a string typed just before the program ended did not arrive"

# The key down of a string alone types it, each time, and leaves nothing held.
guest "$@" down 750 200
sleep 1
guest "$@" check
[ "$(events "$work/xev" | tail -5)" = "$(printf 'MotionNotify\nKeyPress U6F22\nKeyRelease U6F22\nKeyPress U6F22\nKeyRelease U6F22')" ] ||
	fail "a string posted as key down only was not typed once each time"

"$@" idle < /dev/null > "$work/out" 2>&1
grep -q '^killed' "$work/out" || fail "idle: $(cat "$work/out")"
xmodmap -pke | diff "$work/keymap" - || fail "the keyboard mapping was not restored while the program ran"
kill $xev_pid; xev_pid=

guest "$@" own
guest "$@" late

[ $failed = 0 ] && echo "ALL PASSED" || echo FAILED
exit $failed
