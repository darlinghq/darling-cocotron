#!/usr/bin/env bash
# Builds and runs tests/x11-hotkey-modmap.c on the host. It needs Xlib and no X server.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cc -O2 -Wall "$root/tests/x11-hotkey-modmap.c" -lX11 -lpthread -o "$temp/probe"
"$temp/probe"
