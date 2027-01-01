#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real edge rasterizer of Onyx2D/O2Context_builtin.m and records which pixels it paints.
# Usage: tests/onyx2d-single-sample-centre-host.sh
#   Environment: CC (default cc), ONYX2D_SRC_DIR (another copy of Onyx2D/, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${ONYX2D_SRC_DIR:-$root/Onyx2D}
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

s=$src/O2Context_builtin.m
awk '/^typedef struct Edge \{/ {on=1} on {print} /^\} Edge;/ {on=0}' "$src/include/Onyx2D/O2Context_builtin.h" >"$temp/edge.inc"
{
    sed -n '/^void O2RasterizerSetViewport/,/^ONYX2D_STATIC void O2ApplyCoverageAndMaskToSpan_largb32f_PRE/p' "$s" | sed '$d'
    sed -n '/^\/\/ The row, counted from firstY/,/^void O2DContextClipAndFillEdges(/p' "$s" | sed '$d'
} >"$temp/raster.inc"
grep -q '^void O2DContextFillEdgesOnSurface' "$temp/raster.inc" ||
    { echo "FAIL: the rasterizer was not found in $s; update $0" >&2; exit 1; }
# -w: the extracted code is built without the headers it is written against.
${CC:-cc} -std=gnu17 -O2 -g -w -fsanitize=address,undefined -I"$temp" \
    "$root/tests/onyx2d-single-sample-centre-host.c" -lm -o "$temp/sample"
ASAN_OPTIONS=detect_leaks=0 timeout 120 "$temp/sample"
