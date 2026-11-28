#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs egltest on an X11 display and fails when a check fails or the application destroys an X window
# that is already gone (a BadWindow error for a DestroyWindow request). The fixture invalidates a parent
# window that still has a subwindow, and releasing that subwindow must leave the destroying to the parent.
# Other X errors are not looked at: the fixture also makes a GL context current on the drawable of such an
# invalidated window, and the GL driver's own requests for the dead window fail asynchronously, on some
# runs only. Usage:
#   egltest-x11.sh <command that runs egltest>
set -u
out=$(mktemp)
trap 'rm -f "$out"' EXIT
timeout -s KILL 180 "$@" > "$out" 2>&1 < /dev/null
status=$?
failed=0
grep '^CHECK FAIL' "$out" && failed=1
if grep -A1 'X11 ERROR' "$out" | grep -q 'Request code: 4:'; then
    echo "FAIL: DestroyWindow for a window that is already gone:"
    grep -A3 'X11 ERROR' "$out"
    failed=1
fi
grep -q '^RESULT failures=0$' "$out" || { echo "FAIL: egltest did not finish with no failures (exit status $status)"; failed=1; }
[ $failed = 0 ] && echo "PASS: egltest on X11"
[ $failed = 0 ] || { echo "--- test output:"; cat "$out"; }
exit $failed
