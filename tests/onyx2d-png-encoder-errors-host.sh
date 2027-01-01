#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real PNG encoder of Onyx2D/O2Encoder_PNG.m and O2ImageDestinationFinalize of
# Onyx2D/O2ImageDestination.m against the host's libpng under AddressSanitizer, with mock images and consumers.
# Usage: tests/onyx2d-png-encoder-errors-host.sh [OBJC_PREFIX]
#   Environment: CC (default clang), OBJC_RUNTIME (default gcc), OBJC_LIBS (default "-lobjc -lpthread"),
#   OBJC_CFLAGS, ONYX2D_SRC_DIR (another copy of Onyx2D/, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${ONYX2D_SRC_DIR:-$root/Onyx2D}
prefix_flags=()
[ $# -ge 1 ] && prefix_flags=(-I"$1/include" -L"$1/lib")
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/^#ifdef LIBPNG_PRESENT/ {on=1; found=1; next} /^#else/ {on=0} on && !/<elfcalls.h>/ {print} END {exit !found}' \
    "$src/O2Encoder_PNG.m" >"$temp/encoder.inc" ||
    { echo "FAIL: no libpng encoder in O2Encoder_PNG.m; update $0" >&2; exit 1; }
awk '/^bool O2ImageDestinationFinalize\(/ {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
    "$src/O2ImageDestination.m" >"$temp/finalize.inc" ||
    { echo "FAIL: no O2ImageDestinationFinalize in O2ImageDestination.m; update $0" >&2; exit 1; }

# shellcheck disable=SC2086
${CC:-clang} -x objective-c -fobjc-runtime="${OBJC_RUNTIME:-gcc}" -fobjc-exceptions -fno-objc-arc -O2 -g \
    -fsanitize=address,undefined -Wall -Wno-objc-root-class -fconstant-string-class=NSString ${OBJC_CFLAGS:-} \
    -DENCODER_INC="\"$temp/encoder.inc\"" -DFINALIZE_INC="\"$temp/finalize.inc\"" \
    "${prefix_flags[@]}" "$root/tests/onyx2d-png-encoder-errors-host.m" \
    ${OBJC_LIBS:--lobjc -lpthread} -lpng -lz -o "$temp/png-errors"
ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=1:exitcode=66:fast_unwind_on_malloc=0} "$temp/png-errors"
