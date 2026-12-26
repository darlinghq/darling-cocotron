#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real CGContextDrawTiledImage of CoreGraphics/CGContext.m against a mock context that records the tiles.
# It checks the tile geometry, not how Onyx2D rasterizes them (see coregraphics-context-draw-tiled-image.c).
# Usage: tests/coregraphics-context-draw-tiled-image-host.sh
#   Environment: CC (default cc), CG_SRC_DIR (another copy of CoreGraphics/, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${CG_SRC_DIR:-$root/CoreGraphics}
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/^void CGContextDrawTiledImage\(/ {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
    "$src/CGContext.m" >"$temp/tiled.inc" ||
    { echo "FAIL: no CGContextDrawTiledImage in CGContext.m; update $0" >&2; exit 1; }
# The mock is plain C: a pool is counted instead.
sed -i -e 's/NSAutoreleasePool \*pool = \[\[NSAutoreleasePool alloc\] init\];/long pool = ++pools;/' -e 's/\[pool release\];/(void) pool;/' "$temp/tiled.inc"
${CC:-cc} -O2 -g -Wall -fsanitize=address,undefined -DTILED_INC="\"$temp/tiled.inc\"" \
    "$root/tests/coregraphics-context-draw-tiled-image-host.c" -lm -o "$temp/tiled"
timeout 120 "$temp/tiled"
