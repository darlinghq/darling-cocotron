#!/usr/bin/env bash
# Pins the public CGBlendMode numbers and checks that each one reaches its own span function.
# The CGBlendMode and O2BlendMode enums and the dispatch switch of O2ContextSetupPaintAndBlendMode are
# extracted from the sources at test time and compiled on the host against marker span functions.
# Usage: tests/onyx2d-blend-mode-numbering-host.sh
# Environment: CC (default cc), SRC_DIR (another cocotron tree, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${SRC_DIR:-$root}
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/CF_ENUM\(int32_t, CGBlendMode\)/ {on=1; found=1} on {sub(/ CF_SWIFT_NAME\([a-z]*\)/, ""); sub(/CF_ENUM\(int32_t, CGBlendMode\)/, "int"); if (/^};/) {print "} CGBlendMode;"; exit} print} END {exit !found}' \
    "$src/CoreGraphics/include/CoreGraphics/CGContext.h" |
    sed '1s/^typedef int {/typedef enum {/' >"$temp/cg-enum.inc"
awk '/^typedef enum \{/ {buf=""; on=1} on {buf = buf $0 "\n"} on && /^\}/ {on=0; if (/O2BlendMode;/) {printf "%s", buf; found=1}} END {exit !found}' \
    "$src/Onyx2D/include/Onyx2D/O2Context.h" >"$temp/o2-enum.inc"
awk '/^void O2ContextSetupPaintAndBlendMode\(/ {fn=1} fn && /^    switch \(blendMode\) \{/ {on=1; found=1} on {print} on && /^    \}/ {exit} END {exit !found}' \
    "$src/Onyx2D/O2Context_builtin.m" >"$temp/switch.inc"
grep -oE '(O2BlendSpan[A-Za-z]+_8888|O2RasterizeWriteCoverageSpan8888_[A-Za-z]+)' "$temp/switch.inc" |
    sort -u | sed 's/.*/static void &(void) {}/' >"$temp/stubs.inc"

${CC:-cc} -Wall -Werror -I"$temp" "$root/tests/onyx2d-blend-mode-numbering-host.c" -o "$temp/blend-numbering"
"$temp/blend-numbering"
