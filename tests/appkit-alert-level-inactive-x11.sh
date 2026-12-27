#!/bin/sh
# Runs appkit-alert-level-inactive under an X11 window manager and checks the alert's _NET_WM_STATE: not kept above
# while another program has the focus, kept above again once the alert's application is active. Needs xprop, xdotool
# and a program that maps an ordinary window and takes the focus (FOREIGN, default xlogo).
#
#   appkit-alert-level-inactive-x11.sh <command running appkit-alert-level-inactive>

out=$(mktemp) || exit 1
"$@" >"$out" 2>/dev/null &
alert_job=$!

alert_window() {
	for w in $(xprop -root _NET_CLIENT_LIST | grep -o '0x[0-9a-f]*'); do
		xprop -id "$w" WM_NAME | grep -q '"alert-level"' && echo "$w"
	done
}

window=
tries=0
while [ -z "$window" ] && [ $tries -lt 60 ]; do
	sleep 0.3
	window=$(alert_window)
	tries=$((tries + 1))
done
if [ -z "$window" ]; then
	echo "FAIL: no alert window appeared"
	exit 1
fi
${FOREIGN:-xlogo} >/dev/null 2>&1 &
foreign=$!
sleep 2
failed=0
if xprop -id "$window" _NET_WM_STATE | grep -q STATE_ABOVE; then
	echo "FAIL: the alert of an inactive application is kept above"
	failed=1
fi
xdotool windowactivate "$window"
sleep 2
if ! xprop -id "$window" _NET_WM_STATE | grep -q STATE_ABOVE; then
	echo "FAIL: the alert of the active application is not kept above"
	failed=1
fi
kill "$foreign"
wait "$alert_job"
cat "$out"
rm -f "$out"
[ $failed = 0 ] && echo PASS
exit $failed
