#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
# Usage: appkit-window-forced-size-wayland-commits.sh <mode> <wayland-suspended-server output>. Checks the surface sizes
# the guest committed in a run of appkit-window-forced-size-wayland: a fixed-size window that is not forced keeps the
# surface size it chose (28f2bae26); a forced one commits the configured 1000x600; a maximized one then commits a
# smaller surface again (the last check is informational: INFO line, no failure). Prints FAIL lines and exits 1, or exits 0.
mode=$1
server_out=$2
status=0
fail() { echo "FAIL: $mode: $1"; status=1; }
grep -q '^CONFIGURED' "$server_out" || fail "the window was never configured"
case $mode in
plain) ! grep -q '^COMMIT 1000 ' "$server_out" || fail "a surface of the configured size was committed" ;;
maximized|maximized-setframe|sequence|fullscreen|borderless)
    grep -q '^COMMIT 1000 600$' "$server_out" || fail "no surface of 1000x600 was committed" ;;
esac
case $mode in
maximized-setframe)
    last_commit=$(grep '^COMMIT ' "$server_out" | tail -n 1)
    [ "$last_commit" = "COMMIT 1000 600" ] || fail "last committed surface changed after setFrame: $last_commit" ;;
esac
case $mode in
maximized|sequence)
    last=$(grep '^COMMIT ' "$server_out" | tail -n 1 | cut -d' ' -f2)
    # Informational, as the PR describes it: after the unmaximize configure the guest acknowledges it and goes back to its own
    # size, but sends no further surface commit in this run (also without the fix), so the compositor keeps the forced-size
    # buffer. That is a follow-up question for the backend, not a result of this test.
    [ "${last:-1000}" -lt 1000 ] || echo "INFO: $mode: no surface commit after the unmaximize: the last committed surface is still the forced size" ;;
esac
exit $status
