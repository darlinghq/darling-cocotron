#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# Runs tests/cg-capture-window-frames.m (built as $1) on $DISPLAY, a server without a window manager, with four kinds of
# frames around its windows, which tests/cg-capture-window-frames-x11.c makes. $2 is the command that runs the guest binary,
# such as "darling shell"; output goes to $3. Needs cc and the Xlib headers.
set -uo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
test_binary=$1
runner=$2
out=$3
work=$(mktemp -d)
helper=
trap '[ -z "$helper" ] || kill "$helper" 2>/dev/null; rm -rf "$work"' EXIT
cc -Wall "$here/cg-capture-window-frames-x11.c" -lX11 -o "$work/frames" || exit 1
result=0
: > "$out"
for mode in plain pid deep tabs; do
    "$work/frames" $mode > "$work/$mode" &
    helper=$!
    echo "== $mode" >> "$out"
    $runner "$test_binary" $mode >> "$out" 2>&1 < /dev/null || { echo "FAIL: $mode"; result=1; }
    kill "$helper" 2>/dev/null
    wait "$helper" 2>/dev/null
    # Without the window on the screen its absence in the pictures says nothing.
    grep -q '^on the screen: 60000 ' "$work/$mode" || { echo "FAIL: $mode, the window was not shown"; result=1; }
done
cat "$out"
[ $result = 0 ] && echo PASS
exit $result
