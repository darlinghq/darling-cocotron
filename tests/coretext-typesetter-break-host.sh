#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Extracts the real break-iterator template cache, batch collector, and binary-search line/cluster
# break logic from CoreText/CTTypesetter.m and runs equivalence, locale-invalidation, TSan thread-safety,
# and optional benchmark checks against real host ICU.
# Usage: tests/coretext-typesetter-break-host.sh
#   Environment: CC (default clang), OBJC_RUNTIME (default gcc), OBJC_LIBS (default "-lobjc -licuuc -lpthread"),
#   SANITIZE (default "address,undefined"), RUN_BENCH (set to 1 for -O2 benchmark).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src="$root/CoreText/CTTypesetter.m"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '
    /^@interface _CTTypesetter/ { on=1; found=1 }
    on { print }
    on && /^@end/ { closed=1; exit }
    END { exit !(found && closed) }
' "$src" >"$temp/iface.inc" || { echo "FAIL: cannot extract @interface _CTTypesetter" >&2; exit 1; }

awk '
    /^- \(void\)dealloc \{/ { on=1; found=1 }
    on { print }
    on && /^}/ { closed=1; exit }
    END { exit !(found && closed) }
' "$src" >"$temp/dealloc.inc" || { echo "FAIL: cannot extract -dealloc" >&2; exit 1; }

awk '
    /^CTTypesetterRef CTTypesetterCreateWithAttributedStringAndOptions\(/ { on=1; found=1 }
    on { print }
    on && /^}/ { closed=1; exit }
    END { exit !(found && closed) }
' "$src" >"$temp/create.inc" || { echo "FAIL: cannot extract CTTypesetterCreateWithAttributedStringAndOptions" >&2; exit 1; }

awk '
    /^#define KT_TYPESETTER_BREAK_BATCH/ { on=1; found=1 }
    on { print }
    on && /^CFIndex CTTypesetterSuggestClusterBreak\(/ { last=1 }
    last && /^}/ { closed=1; exit }
    END { exit !(found && last && closed) }
' "$src" >"$temp/impl.inc" || { echo "FAIL: cannot extract suggestBreak implementation" >&2; exit 1; }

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
    -Wno-deprecated-declarations \
    -fconstant-string-class=NSString \
    -DIFACE_INC="\"$temp/iface.inc\"" \
    -DDEALLOC_INC="\"$temp/dealloc.inc\"" \
    -DCREATE_INC="\"$temp/create.inc\"" \
    -DIMPL_INC="\"$temp/impl.inc\"" \
    -DRUN_BENCH="${RUN_BENCH:-0}" \
    "$root/tests/coretext-typesetter-break-host.m" \
    ${OBJC_LIBS:--lobjc -licuuc -lpthread} \
    -o "$temp/typesetter-break-host"

if [ "${RUN_BENCH:-0}" = "1" ]; then
    "$temp/typesetter-break-host"
else
    # Ignore GCC libobjc one-time __objc_exec_class metadata; keep leak checks active for our code.
    printf 'leak:__objc_exec_class\n' >"$temp/lsan.supp"
    TSAN_OPTIONS=${TSAN_OPTIONS:-exitcode=66} \
    ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=1:exitcode=67} \
    LSAN_OPTIONS=${LSAN_OPTIONS:-suppressions="$temp/lsan.supp"} \
    UBSAN_OPTIONS=${UBSAN_OPTIONS:-print_stacktrace=1:halt_on_error=1} \
    "$temp/typesetter-break-host"
fi
