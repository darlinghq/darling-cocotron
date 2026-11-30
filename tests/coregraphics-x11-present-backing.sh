#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of coregraphics-x11-present-backing: reads the pixels of the window the program presented a padded backing
# in, from the X server on $DISPLAY.
# Usage: coregraphics-x11-present-backing.sh <command that runs coregraphics-x11-present-backing>
# (the command gets the directory the program watches as its last argument, with $GUEST_PATH_PREFIX in front of it
# when the program sees the host's files under a prefix; in a Darling guest: /Volumes/SystemRoot).
# Needs a C compiler with the Xlib headers.
set -u
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
out=$(mktemp)
dir=$(mktemp -d)
probe=$dir/probe
cc -Wall "$here/coregraphics-x11-present-backing-probe.c" -lX11 -o "$probe" || { echo "FAIL: no probe"; exit 1; }
"$@" "${GUEST_PATH_PREFIX:-}$dir" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$out" "$dir"' EXIT
for _ in $(seq 400); do grep -q '^READY' "$out" && break; kill -0 $pid 2>/dev/null || break; sleep 0.1; done
grep '^SKIP' "$out" && exit 0
grep -q '^READY' "$out" || { echo "FAIL: the program never became ready (it may have crashed)"; cat "$out"; echo "RESULT failures=1"; exit 1; }
status=0
ok() { echo "PASS: $1"; }
bad() { echo "FAIL: $1"; status=1; }
grep '^\(PASS\|FAIL\)' "$out" | sed 's/^/program: /'
grep -q '^FAIL' "$out" && status=1
window=$(sed -n 's/^WINDOW //p' "$out")
sleep 0.3
pixels=$("$probe" "$window" 0,0 63,0 0,23 63,23 0,24 63,24 0,47 63,47 32,10 32,40)
pixel() { sed -n "s/^$1 //p" <<< "$pixels"; }
for p in 0,0 63,0 0,23 63,23 32,10; do
  [ "$(pixel $p)" = FF0000 ] && ok "the top half is red at $p" || bad "pixel $p is $(pixel $p), not FF0000"
done
for p in 0,24 63,24 0,47 63,47 32,40; do
  [ "$(pixel $p)" = 0000FF ] && ok "the bottom half is blue at $p" || bad "pixel $p is $(pixel $p), not 0000FF"
done
kill -0 $pid 2>/dev/null && ok "the program is still running" || bad "the program died"
touch "$dir/go"
wait $pid 2>/dev/null
[ $status = 0 ] && echo "RESULT failures=0" || echo "RESULT failures=1"
exit $status
