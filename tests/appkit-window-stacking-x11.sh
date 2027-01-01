#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Compares the X server's stacking order with the calls of tests/appkit-window-stacking.m, on $DISPLAY with a window
# manager, with another program's window on top at first. Usage:
#   appkit-window-stacking-x11.sh <command that runs "appkit-window-stacking 2">
# Needs xprop and xlogo (or another program in $FOREIGN whose window has that name).
set -u
work=$(mktemp -d)
pid= other=
trap 'kill $pid $other 2>/dev/null; rm -rf "$work"' EXIT
"$@" > "$work/out" 2>&1 < /dev/null &
pid=$!
for _ in $(seq 1200); do grep -q '^READY' "$work/out" && break; sleep 0.1; done
grep -q '^READY' "$work/out" || { echo "FAIL: the test never became ready"; cat "$work/out"; exit 1; }

# the window manager's order, front first
stacking() {
	for id in $(xprop -root _NET_CLIENT_LIST_STACKING | sed 's/.*# //; s/,//g' | tr ' ' '\n' | tac); do
		xprop -id "$id" _NET_WM_NAME WM_NAME WM_CLASS 2>/dev/null | grep -o 'stack-[a-z0-9]*\|xlogo' | head -1
	done | tr '\n' ' '
}
${FOREIGN:-xlogo} -geometry 300x200+200+200 &
other=$!
status=0 seen=0
while kill -0 $pid 2>/dev/null; do
	n=$(grep -c '^STACK' "$work/out")
	if [ "$n" -gt "$seen" ]; then
		seen=$n
		sleep 0.5
		want=$(grep '^STACK' "$work/out" | sed -n "${n}p" | cut -c7-)
		got=$(stacking)
		# the floating panel stays in front of everything; then the windows in the order of the calls
		case "$got" in
			"stack-panel $want "*) echo "PASS: step $n: $got" ;;
			*) echo "FAIL: step $n: the server has '$got', wanted 'stack-panel $want ...'"; status=1 ;;
		esac
	fi
	sleep 0.1
done
wait $pid || status=1
grep -v '^READY\|^STACK' "$work/out"
exit $status
