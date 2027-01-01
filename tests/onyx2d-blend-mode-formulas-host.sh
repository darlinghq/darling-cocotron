#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Checks the span functions of Onyx2D/O2argb32f.m against the W3C blend formulas, on the host. The file is
# plain C apart from its #import lines, so all of it is compiled.
# Usage: tests/onyx2d-blend-mode-formulas-host.sh
#   Environment: CC (default cc), SRC_DIR (another cocotron tree, to check the test fails there),
#   O2FLOAT (double, the type on 64-bit targets, or float).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${SRC_DIR:-$root}
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/^static inline (int|O2Float) RI_(ISNAN|MAX|MIN|CLAMP)\(/ {on=1; n++} on {print} /^}/ {on=0} END {exit n != 4}' \
    "$src/Onyx2D/include/Onyx2D/VGmath.h" >"$temp/minmax.inc"
awk '/^typedef float O2Float32;/ {on=1; found=1} on {print} /^} O2argb32f;/ {if (on) exit} END {exit !found}' \
    "$src/Onyx2D/include/Onyx2D/O2argb32f.h" >"$temp/argb.inc"
sed '/^#import/d' "$src/Onyx2D/O2argb32f.m" >"$temp/spans.inc"

${CC:-cc} -O2 -Wall -Werror -DO2FLOAT="${O2FLOAT:-double}" -I"$temp" \
    "$root/tests/onyx2d-blend-mode-formulas-host.c" -o "$temp/formulas" -lm
"$temp/formulas"
