#!/bin/sh
# Host test, needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-image-indexed.sh
set -eu

tests=$(dirname "$0")
source="$tests/../Onyx2D/O2Image.m"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

{
    sed -n '/^static inline [A-Za-z0-9_]* RI_INT_CLAMP(.*{$/,/^}$/p' "$tests/../Onyx2D/include/Onyx2D/VGmath.h"
    sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC_INLINE uint8_t blankSample(/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC const uint8_t \*scanlineOrBlank(.*{$/,/^}$/p' "$source"
    sed -n '/^O2argb8u \*O2ImageRead_I8_to_argb8u(.*[^;]$/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC BOOL initFunctionsForIndexedColorSpace(/,/^}$/p' "$source"
} >"$out/indexed.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -fsanitize=address,undefined \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-indexed.m" -lobjc
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
