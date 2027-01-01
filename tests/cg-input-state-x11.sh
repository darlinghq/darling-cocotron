#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# Host test: tests/cg-input-state-x11.c against an X server without a screen, on the first free display number from
# 200 up. Usage: cg-input-state-x11.sh [source tree]   (CC selects the compiler). Needs Xvfb, libX11 and libXtst.
set -euo pipefail
S=${1:-$(dirname "$0")/..}
work=$(mktemp -d)
server=
cleanup() {
    [ -z "$server" ] || { kill "$server"; wait "$server" || true; }
    rm -f "$work/test" "$work/server.log"
    rmdir "$work"
}
trap cleanup EXIT
"${CC:-cc}" -Wall -Wno-unused-parameter -pthread -o "$work/test" "$S/tests/cg-input-state-x11.c" -lX11 -lXtst
number=200
while [ -e "/tmp/.X11-unix/X$number" ] || [ -e "/tmp/.X$number-lock" ]; do number=$((number + 1)); done
Xvfb ":$number" -screen 0 1024x768x24 -nolisten tcp > "$work/server.log" 2>&1 &
server=$!
for _ in $(seq 100); do [ -e "/tmp/.X11-unix/X$number" ] && break; sleep 0.1; done
DISPLAY=":$number" timeout 60 "$work/test"
