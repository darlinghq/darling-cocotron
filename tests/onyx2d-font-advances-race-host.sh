#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real O2FontGetGlyphAdvances of Onyx2D/O2Font.m, and -fetchAdvances and the other methods of
# Onyx2D/O2Font_freetype.m that call FreeType on the face, and the functions there that create and destroy faces,
# from several threads under ThreadSanitizer, against a mock FreeType (no Foundation, no FreeType).
# Usage: tests/onyx2d-font-advances-race-host.sh [OBJC_PREFIX]
#   Environment: CC (default clang), OBJC_RUNTIME (default gcc), OBJC_LIBS (default "-lobjc -lpthread"),
#   OBJC_CFLAGS, ONYX2D_SRC_DIR (another copy of Onyx2D/, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${ONYX2D_SRC_DIR:-$root/Onyx2D}
prefix_flags=()
[ $# -ge 1 ] && prefix_flags=(-I"$1/include" -L"$1/lib")
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/^- \(void\) fetchAdvances \{/ {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
    "$src/O2Font_freetype.m" >"$temp/fetch.inc" ||
    { echo "FAIL: no -fetchAdvances in O2Font_freetype.m; update $0" >&2; exit 1; }
awk '/^- \(BOOL\) getGlyphAdvances:/ {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
    "$src/O2Font.m" >"$temp/base_get.inc" ||
    { echo "FAIL: no -getGlyphAdvances: in O2Font.m; update $0" >&2; exit 1; }
awk '/^BOOL O2FontGetGlyphAdvances\(/ {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
    "$src/O2Font.m" >"$temp/get.inc" ||
    { echo "FAIL: no O2FontGetGlyphAdvances in O2Font.m; update $0" >&2; exit 1; }
for method in 'copyVariationAxes' 'copyFaceName' 'copyFullName' 'copyTableTags' 'copyTableForTag:' \
    'glyphWithGlyphName:' 'copyGlyphNameForGlyph:' 'getGlyphs:' 'boundingRectForGlyph:' 'verticalAdvanceForGlyph:' \
    'coveredCharacterSet' 'hasKerning' 'getASCIIGlyphs:' 'glyphForCodePoint:' 'getGlyphAdvances:'; do
    awk -v name=") $method" '/^- \(/ && index($0, name) {on=1; found=1} on {print; if (/^}/) on=0} END {exit !found}' \
        "$src/O2Font_freetype.m" >>"$temp/methods.inc" ||
        { echo "FAIL: no -$method in O2Font_freetype.m; update $0" >&2; exit 1; }
done

# The lock around the shared library and the functions that create and destroy faces.
awk '/^static pthread_mutex_t freeTypeFaceLock/ {on=1; found=1} on {print} /^static void doneFace\(/ {last=1}
    last && /^}/ {exit} END {exit !found || !last}' "$src/O2Font_freetype.m" >"$temp/faces.inc" ||
    { echo "FAIL: no face lock in O2Font_freetype.m; update $0" >&2; exit 1; }

# shellcheck disable=SC2086
${CC:-clang} -x objective-c -fobjc-runtime="${OBJC_RUNTIME:-gcc}" -fobjc-exceptions -fno-objc-arc -O2 -g \
    -fsanitize=thread -Wall -Wno-objc-root-class -fconstant-string-class=NSString ${OBJC_CFLAGS:-} \
    -DFETCH_INC="\"$temp/fetch.inc\"" -DBASE_GET_INC="\"$temp/base_get.inc\"" -DGET_INC="\"$temp/get.inc\"" \
    -DMETHODS_INC="\"$temp/methods.inc\"" -DFACES_INC="\"$temp/faces.inc\"" \
    "${prefix_flags[@]}" "$root/tests/onyx2d-font-advances-race-host.m" ${OBJC_LIBS:--lobjc -lpthread} \
    -o "$temp/advances-race"
TSAN_OPTIONS=${TSAN_OPTIONS:-exitcode=66} "$temp/advances-race"
