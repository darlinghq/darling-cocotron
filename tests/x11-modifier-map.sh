#!/usr/bin/env bash
# Builds and runs tests/x11-modifier-map.c on the host. It needs Xlib's headers only, no X server.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cc -O2 -Wall -Wextra "$root/tests/x11-modifier-map.c" -o "$temp/probe"
"$temp/probe"
