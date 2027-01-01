#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Extracts the real run-building and line-building functions from CoreText/CTLine.m and
# tests them against minimal CF/CoreText mocks under AddressSanitizer + UndefinedBehaviorSanitizer.
# Usage: tests/coretext-ctline-fast-host.sh
#   Environment: CC (default clang), CORETEXT_SRC_DIR (default <repo>/CoreText), RUN_BENCH=1
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${CORETEXT_SRC_DIR:-$root/CoreText}
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '
/^#define KT_RUN_STACK_CAP / {on=1; found=1}
/^static CFDictionaryRef createClusterRun\(/ {if (on) closed=1; on=0}
on {print}
END {exit !(found && closed)}
' "$src/CTLine.m" >"$temp/run_and_flags.inc" ||
    { echo "FAIL: could not extract createRunWithGlyphs/scanClusterRunFlags from CTLine.m" >&2; exit 1; }

awk '
/^CTLineRef KTCoreTextCreateLineWithRange\(/ {on=1; found=1}
on {print; if (/^}/) {closed=1; exit}}
END {exit !(found && closed)}
' "$src/CTLine.m" >"$temp/line.inc" ||
    { echo "FAIL: could not extract KTCoreTextCreateLineWithRange from CTLine.m" >&2; exit 1; }

awk '
/^static bool isLineSeparator\(/ {on=1; found=1}
on {print; if (/^}/) {closed=1; exit}}
END {exit !(found && closed)}
' "$src/CTLine.m" >"$temp/sep.inc" ||
    { echo "FAIL: could not extract isLineSeparator from CTLine.m" >&2; exit 1; }

awk '
/^static CFRange clippedStringRange\(/ {on=1; found=1}
on {print; if (/^}/) {closed=1; exit}}
END {exit !(found && closed)}
' "$src/CTLine.m" >"$temp/clip.inc" ||
    { echo "FAIL: could not extract clippedStringRange from CTLine.m" >&2; exit 1; }

if [ "${RUN_BENCH:-0}" = "1" ]; then
    ${CC:-clang} -O2 -Wall -Wextra -Werror -DRUN_BENCH \
        -I"$src" -I"$root/tests" \
        -DSEP_INC="\"$temp/sep.inc\"" \
        -DCLIP_INC="\"$temp/clip.inc\"" \
        -DRUN_FLAGS_INC="\"$temp/run_and_flags.inc\"" \
        -DLINE_INC="\"$temp/line.inc\"" \
        "$root/tests/coretext-ctline-fast-host.c" -o "$temp/ctline-bench"
    "$temp/ctline-bench"
else
    ${CC:-clang} -O1 -g -fsanitize=address,undefined -Wall -Wextra -Werror \
        -I"$src" -I"$root/tests" \
        -DSEP_INC="\"$temp/sep.inc\"" \
        -DCLIP_INC="\"$temp/clip.inc\"" \
        -DRUN_FLAGS_INC="\"$temp/run_and_flags.inc\"" \
        -DLINE_INC="\"$temp/line.inc\"" \
        "$root/tests/coretext-ctline-fast-host.c" -o "$temp/ctline-test"
    "$temp/ctline-test"
fi
