#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# A rootful Xwayland has a screen of its own: programs can capture it, and posted input drives it. A rootless one, as in
# a desktop session, has not: a capture fails, and posted input does not reach the server.
# Usage: x11-xwayland-screen-and-input.sh <command that runs x11-xwayland-screen-and-input>
# $WAYLAND_DISPLAY must be a throwaway compositor (kwin_wayland --virtual): the test opens a window there. The command must
# pass $DISPLAY on. Needs Xwayland, xsetroot and xdotool.
set -u
failed=0
server=
trap '[ -n "$server" ] && kill $server 2>/dev/null' EXIT

expect() { [ "$1" = "$2" ] && echo "PASS $3 ($1)" || { echo "FAIL $3: $1, not $2"; failed=1; }; }

# <picture that is expected> <pointer that is expected> <name> <options of Xwayland>...
try() {
	local picture=$1 pointer=$2 name=$3 out number
	shift 3
	exec 3< <(exec Xwayland -displayfd 1 -noreset -nolisten tcp "$@" 2>/dev/null)
	server=$!
	read -r -t 10 number <&3 || { echo "FAIL Xwayland $* did not start"; failed=1; return; }
	export DISPLAY=:$number
	xsetroot -solid '#3366cc'
	xdotool mousemove 50 60
	out=$("${command[@]}" < /dev/null 2>&1)
	expect "$(grep '^picture' <<< "$out")" "picture $picture" "$name: capture"
	expect "$(xdotool getmouselocation | cut -d' ' -f1,2)" "$pointer" "$name: posted movement"
	kill $server
	wait $server 2>/dev/null
	server=
}

command=("$@")
try 3366cc "x:300 y:200" rootful -geometry 800x600
try none "x:50 y:60" rootless -rootless
[ $failed = 0 ] && echo "ALL PASSED"
exit $failed
