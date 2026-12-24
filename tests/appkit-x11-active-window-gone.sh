#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-x11-active-window-gone.m (built as $1) on $DISPLAY while another client keeps making a window
# the focused one (_NET_ACTIVE_WINDOW) and destroying it (x11-active-window-gone.c). The X11 backend watches the
# focused window of another client to judge occlusion; that window can be gone between the server naming it and the
# backend's requests about it, and the resulting BadWindow is no error. The same holds for the list of all windows,
# which the program keeps asking for. The test fails when the X server reported any
# error to the program. $2 is the command that runs the guest binary, such as "darling shell"; output goes to $3.
# Needs cc and Xlib headers for the helper.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
test_binary=$1
runner=$2
out=$3
work=$(mktemp -d)
helper=
guest=
trap 'set +e; [ -z "$helper" ] || kill "$helper" 2>/dev/null; [ -z "$guest" ] || kill "$guest" 2>/dev/null; rm -rf "$work"' EXIT
cc -Wall "$here/x11-active-window-gone.c" -lX11 -o "$work/gone"
: > "$out"
$runner "$test_binary" 12 > "$out" 2>&1 < /dev/null &
guest=$!
for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
"$work/gone" 8 &
helper=$!
wait "$guest" || true
kill "$helper" 2>/dev/null || true
if grep -q 'X11 ERROR' "$out"; then
    echo "FAIL: the X server reported an error to the program:"
    grep -A3 'X11 ERROR' "$out"
    exit 1
fi
grep -q '^DONE' "$out" || { echo "FAIL: the program did not finish"; cat "$out"; exit 1; }
echo "PASS: no X error for focused windows of another client that go away"
