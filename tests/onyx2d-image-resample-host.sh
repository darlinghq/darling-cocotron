#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Extracts resampling functions from both HEAD (baseline) and working-tree Onyx2D/O2Image.m,
# then runs bit-exact differential tests under ASan+UBSan+LSan or -O2 benchmarks.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

extract_blend() {
    awk '
        /^static inline O2argb8u O2argb8uMultiplyByCoverageAdd\(/ { on=1; found=1 }
        on { print }
        on && /^}/ { closed=1; exit }
        END { exit !(found && closed) }
    ' "$root/Onyx2D/include/Onyx2D/O2argb8u.h" >"$temp/blend-helper.inc"
}

extract_fn() {
    local file="$1" prefix="$2"
    PREFIX="$prefix" awk '
        BEGIN { p = ENVIRON["PREFIX"] }
        substr($0, 1, length(p)) == p { on=1; found=1 }
        on { print }
        on && /^}/ { closed=1; exit }
        END { exit !(found && closed) }
    ' "$file"
}

extract_blend

# Working tree (optimized).
{
    extract_fn "$root/Onyx2D/O2Image.m" 'ONYX2D_STATIC_INLINE uint8_t blankSample('
    extract_fn "$root/Onyx2D/O2Image.m" 'ONYX2D_STATIC const uint8_t *scanlineOrBlank('
    extract_fn "$root/Onyx2D/O2Image.m" 'O2ImageReadTileSpanExtendEdge_largb8u_PRE('
    extract_fn "$root/Onyx2D/O2Image.m" 'O2ImageReadRowSlice_largb8u_PRE('
    extract_fn "$root/Onyx2D/O2Image.m" 'O2ImageIsDirectBGRA8888('
    extract_fn "$root/Onyx2D/O2Image.m" 'void O2ImageBilinear_largb8u_PRE('
    extract_fn "$root/Onyx2D/O2Image.m" 'void O2ImagePointSampling_largb8u_PRE('
    extract_fn "$root/Onyx2D/O2Image.m" 'void O2ImageBilinearFloatTranslate_largb8u_PRE('
    extract_fn "$root/Onyx2D/O2Image.m" 'void O2ImageIntegerTranslate_largb8u_PRE('
} | sed 's/^O2ImageReadTileSpanExtendEdge_largb8u_PRE(/static inline void O2ImageReadTileSpanExtendEdge_largb8u_PRE(/' \
  | sed 's/^O2ImageReadRowSlice_largb8u_PRE(/static inline const O2argb8u *O2ImageReadRowSlice_largb8u_PRE(/' \
  | sed 's/^O2ImageIsDirectBGRA8888(/static inline BOOL O2ImageIsDirectBGRA8888(/' \
  >"$temp/opt.inc"

# HEAD (baseline).
if [ -n "${BASE_O2IMAGE:-}" ]; then
    cp "$BASE_O2IMAGE" "$temp/base-O2Image.m"
else
    git -C "$root" show HEAD:Onyx2D/O2Image.m >"$temp/base-O2Image.m"
fi
{
    extract_fn "$temp/base-O2Image.m" 'O2ImageReadTileSpanExtendEdge_largb8u_PRE('
    # Helpers that a baseline has only if it is new enough to call them.
    extract_fn "$temp/base-O2Image.m" 'O2ImageReadRowSlice_largb8u_PRE(' || true
    extract_fn "$temp/base-O2Image.m" 'O2ImageIsDirectBGRA8888(' || true
    extract_fn "$temp/base-O2Image.m" 'void O2ImageBilinear_largb8u_PRE('
    extract_fn "$temp/base-O2Image.m" 'void O2ImagePointSampling_largb8u_PRE('
    extract_fn "$temp/base-O2Image.m" 'void O2ImageBilinearFloatTranslate_largb8u_PRE('
    extract_fn "$temp/base-O2Image.m" 'void O2ImageIntegerTranslate_largb8u_PRE('
} | sed 's/^O2ImageReadTileSpanExtendEdge_largb8u_PRE(/static inline void O2ImageReadTileSpanExtendEdge_largb8u_PRE(/' \
  | sed 's/^O2ImageReadRowSlice_largb8u_PRE(/static inline const O2argb8u *O2ImageReadRowSlice_largb8u_PRE(/' \
  | sed 's/^O2ImageIsDirectBGRA8888(/static inline BOOL O2ImageIsDirectBGRA8888(/' \
  >"$temp/base.inc"

opt="-O2 -g"
san_flags=()
if [ "${RUN_BENCH:-0}" != "1" ]; then
    san="${SANITIZE:-address,undefined}"
    if [ -n "$san" ] && [ "$san" != "none" ]; then
        san_flags=(-fsanitize="$san")
        opt="-O1 -g"
    fi
fi

${CC:-clang} $opt "${san_flags[@]}" -Wall -Wextra -Wno-unused-parameter -Wno-unused-function \
    -DBLEND_HELPER_INC="\"$temp/blend-helper.inc\"" \
    -DOPT_INC="\"$temp/opt.inc\"" \
    -DBASE_INC="\"$temp/base.inc\"" \
    -DRUN_BENCH="${RUN_BENCH:-0}" \
    "$root/tests/onyx2d-image-resample-host.m" \
    -lm -o "$temp/o2image-resample-host"

"$temp/o2image-resample-host"
