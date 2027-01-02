#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (C) 2027 Lubos Dolezel
#
# Runs the test with a keyboard on the seat: a headless compositor has none, and without one no window has the keyboard
# focus. wtype's virtual keyboard stays for as long as wtype runs. A compositor does not let a program take the focus,
# so the script switches to the other window, as the user would with sway's key binding, when the test asks for it.
# Usage: appkit-application-close-keeps-active-wayland.sh <runner...> <guest binary>
wtype -s 600000 -k F24 >/dev/null 2>&1 &
keyboard=$!
trap 'kill $keyboard 2>/dev/null' EXIT
trap 'exit 143' TERM INT
sleep 0.5
status=$(mktemp)
{ "$@"; echo $? > "$status"; } | while IFS= read -r line; do
	printf '%s\n' "$line"
	case $line in
		*"activate the other application now"*) swaymsg -q '[title="close-keeps-other"] focus' ;;
	esac
done
result=$(cat "$status")
rm -f "$status"
exit "${result:-1}"
