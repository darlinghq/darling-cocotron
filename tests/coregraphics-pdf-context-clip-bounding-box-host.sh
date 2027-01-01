#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real O2ContextGetClipBoundingBox of Onyx2D/O2Context.m on a PDF context that has the real -deviceBounds
# of Onyx2D/O2PDFContext.m, against a mock graphics state.
# Usage: tests/coregraphics-pdf-context-clip-bounding-box-host.sh [OBJC_PREFIX]
#   Environment: CC (default clang), OBJC_RUNTIME (default gcc), OBJC_LIBS (default "-lobjc -lpthread"),
#   OBJC_CFLAGS, ONYX2D_SRC_DIR (another copy of Onyx2D/, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${ONYX2D_SRC_DIR:-$root/Onyx2D}
prefix_flags=()
[ $# -ge 1 ] && prefix_flags=(-I"$1/include" -L"$1/lib")
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

# A tree without -deviceBounds leaves these empty, and the test fails on what it gets.
awk '/^- \(O2Rect\) deviceBounds/ {on=1} on {print; if (/^}/) on=0}' "$src/O2Context.m" >"$temp/base.inc"
awk '/^- \((O2Rect\) deviceBounds|void\) setRepeatedImage:|void\) drawImage:)/ {on=1} on {print; if (/^}/) on=0}' \
    "$src/O2PDFContext.m" >"$temp/pdf.inc"
awk '/^O2Rect O2ContextGetClipBoundingBox\(/ {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
    "$src/O2Context.m" >"$temp/box.inc" ||
    { echo "FAIL: no O2ContextGetClipBoundingBox in O2Context.m; update $0" >&2; exit 1; }

# shellcheck disable=SC2086
${CC:-clang} -x objective-c -fobjc-runtime="${OBJC_RUNTIME:-gcc}" -fobjc-exceptions -fno-objc-arc -O2 -g \
    -Wall -Wno-objc-root-class -Wno-incomplete-implementation \
    -fconstant-string-class=NSString ${OBJC_CFLAGS:-} \
    -DBASE_INC="\"$temp/base.inc\"" -DPDF_INC="\"$temp/pdf.inc\"" -DBOX_INC="\"$temp/box.inc\"" \
    "${prefix_flags[@]}" "$root/tests/coregraphics-pdf-context-clip-bounding-box-host.m" \
    ${OBJC_LIBS:--lobjc -lpthread} -o "$temp/box"
timeout 60 "$temp/box"
