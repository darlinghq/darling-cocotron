#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs egltest on an X11 display and fails when a check fails or the X server reported an error to the
# application. The fixture drives native subwindows through frames that are not geometry (not a number, a
# negative or huge size), moves them outside their parent and invalidates a parent window that still has a
# subwindow; none of that may reach the server as an invalid request or leave a request for a window that is
# already gone (a BadWindow error). Usage:
#   egltest-x11.sh <command that runs egltest>
set -u
out=$(mktemp)
trap 'rm -f "$out"' EXIT
timeout -s KILL 180 "$@" > "$out" 2>&1 < /dev/null
status=$?
failed=0
grep '^CHECK FAIL' "$out" && failed=1
if grep -q 'X11 ERROR' "$out"; then
    echo "FAIL: the X server reported an error to the application:"
    grep -A3 'X11 ERROR' "$out"
    failed=1
fi
grep -q '^RESULT failures=0$' "$out" || { echo "FAIL: egltest did not finish with no failures (exit status $status)"; failed=1; }
[ $failed = 0 ] && echo "PASS: egltest on X11"
[ $failed = 0 ] || { echo "--- test output:"; cat "$out"; }
exit $failed
