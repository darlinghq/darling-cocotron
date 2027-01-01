#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Extracts the real blend functions from Onyx2D/O2argb8u.m and glyph rendering/smoothing cache logic
# from Onyx2D/O2Context_builtin_FT.m, then runs bit-exact differential tests, TSan stress, or -O2 benchmarks.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
ft_src="$root/Onyx2D/O2Context_builtin_FT.m"
blend_src="$root/Onyx2D/O2argb8u.m"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '
    /^void O2BlendSpanNormal_8888\(/ { on=1; found=1 }
    on { print }
    on && /^void O2BlendSpanPlusLighter_8888\(/ { last=1 }
    last && /^}/ { closed=1; exit }
    END { exit !(found && last && closed) }
' "$blend_src" >"$temp/blend.inc" || { echo "FAIL: cannot extract O2BlendSpan*_8888" >&2; exit 1; }

awk '
    /^static O2argb8u solidColorFromFill\(/ { on=1; found=1 }
    on { print }
    on && /^static void renderFreeTypeBitmap\(/ { last=1 }
    last && /^}/ { closed=1; exit }
    END { exit !(found && last && closed) }
' "$ft_src" >"$temp/impl.inc" || { echo "FAIL: cannot extract render helpers from O2Context_builtin_FT.m" >&2; exit 1; }

awk '
    /^- \(void\) show(Mask)?Glyphs: \(const O2Glyph \*\) glyphs/ { on=1; found++ }
    on { print }
    on && /^}/ { on=0; closed++ }
    END { exit !(found == 2 && closed == 2) }
' "$ft_src" >"$temp/show.inc" || { echo "FAIL: cannot extract -showGlyphs:advances:count: and -showMaskGlyphs:advances:count:" >&2; exit 1; }

opt="-O2 -g"
san_flags=()
if [ "${RUN_BENCH:-0}" != "1" ]; then
    san="${SANITIZE:-address,undefined}"
    if [ -n "$san" ] && [ "$san" != "none" ]; then
        san_flags=(-fsanitize="$san")
        opt="-O1 -g"
    fi
fi

# shellcheck disable=SC2086
${CC:-clang} -x objective-c -fobjc-runtime="${OBJC_RUNTIME:-gcc}" -fobjc-exceptions -fno-objc-arc \
    $opt "${san_flags[@]}" -Wall -Wextra -Wno-unused-parameter -Wno-objc-root-class \
    -DBLEND_INC="\"$temp/blend.inc\"" \
    -DIMPL_INC="\"$temp/impl.inc\"" \
    -DSHOW_INC="\"$temp/show.inc\"" \
    -DRUN_BENCH="${RUN_BENCH:-0}" \
    "$root/tests/onyx2d-ft-glyph-render-host.m" \
    ${OBJC_LIBS:--lobjc -lm -lpthread} \
    -o "$temp/ft-glyph-render-host"

if [ "${RUN_BENCH:-0}" = "1" ]; then
    "$temp/ft-glyph-render-host"
else
    # Ignore GCC libobjc one-time __objc_exec_class metadata; keep leak checks active for our code.
    printf 'leak:__objc_exec_class\n' >"$temp/lsan.supp"
    TSAN_OPTIONS=${TSAN_OPTIONS:-exitcode=66} \
    ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=1:exitcode=67} \
    LSAN_OPTIONS=${LSAN_OPTIONS:-suppressions="$temp/lsan.supp"} \
    UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1} \
    "$temp/ft-glyph-render-host"
fi
