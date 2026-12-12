#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
# Usage: appkit-window-forced-size-wayland-commits.sh <mode> <wayland-suspended-server output>. Checks the surface sizes
# the guest committed in a run of appkit-window-forced-size-wayland: a fixed-size window that is not forced keeps the
# surface size it chose (28f2bae26); a forced one commits the configured 1000x600; a maximized one then commits a
# smaller surface again. Prints FAIL lines and exits 1, or exits 0.
mode=$1
server_out=$2
status=0
fail() { echo "FAIL: $mode: $1"; status=1; }
grep -q '^CONFIGURED' "$server_out" || fail "the window was never configured"
case $mode in
plain) ! grep -q '^COMMIT 1000 ' "$server_out" || fail "a surface of the configured size was committed" ;;
maximized|sequence|fullscreen|borderless)
    grep -q '^COMMIT 1000 600$' "$server_out" || fail "no surface of 1000x600 was committed" ;;
esac
case $mode in
maximized|sequence)
    last=$(grep '^COMMIT ' "$server_out" | tail -n 1 | cut -d' ' -f2)
    [ "${last:-1000}" -lt 1000 ] || fail "the last committed surface is still the forced size" ;;
esac
exit $status
