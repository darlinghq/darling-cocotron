#!/bin/bash
# Copyright (C) 2026 Darling contributors
# After the last display stream of chosen windows the X server stops to keep the windows' pixels, some seconds later, and
# the window that the capture made for itself is gone. The next stream works as the first one did.
# Needs an X display without a compositing window manager, which has the server keep all windows' pixels itself, and gcc
# with the X11 headers. 64-bit only: 32-bit processes have no such streams.
# usage: cg-display-stream-release-x11.sh TEST_BINARY RUNNER
#   TEST_BINARY: cg-display-stream-release.m built for the guest, as a path in the guest
#   RUNNER: the command that runs a guest program with its arguments on $DISPLAY, and writes its output as it comes
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cc -Wall "$here/cg-display-stream-release-x11.c" -lX11 -l:libXcomposite.so.1 -o "$work/look" || exit 1
$2 "$1" 2>&1 < /dev/null | "$work/look"
result=("${PIPESTATUS[@]}")
[ "${result[*]}" = "0 0" ] && echo PASS && exit 0
echo "FAILED (${result[*]})"
exit 1
