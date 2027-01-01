#!/usr/bin/env bash
# Runs tests/x11-image-destroy.c.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cc -Wall -Wextra "$root/tests/x11-image-destroy.c" -o "$temp/probe"
"$temp/probe"
