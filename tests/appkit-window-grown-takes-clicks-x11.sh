#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Driver of appkit-window-grown-takes-clicks: clicks with XTest on $DISPLAY, which must have a reparenting window
# manager, near the top and near the bottom of the content of the window "grown-clicks". Usage:
#   appkit-window-grown-takes-clicks-x11.sh <command that runs appkit-window-grown-takes-clicks>
# Needs a C compiler with the Xlib and XTest headers (the injector).
set -u
work=$(mktemp -d)
out=$work/out
here=$(cd "$(dirname "$0")" && pwd)
cc -o "$work/xptr" "$here/x11-xtest-pointer.c" -lX11 -lXtst || { echo "FAIL: cannot build the pointer injector"; exit 1; }

"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'kill $pid 2>/dev/null; rm -rf "$work"' EXIT

for _ in $(seq 900); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
read -r _ x y width height < <(grep '^CONTENT ' "$out")
cx=$((x + width / 2))
"$work/xptr" 100 m:$cx:$((y + 20)) b:1:1 b:1:0 w:300 m:$cx:$((y + height - 20)) b:1:1 b:1:0

for _ in $(seq 400); do grep -q -E '^(ALL PASSED|FAILED)' "$out" && break; sleep 0.1; done
wait $pid
status=$?
cat "$out"
exit $status
