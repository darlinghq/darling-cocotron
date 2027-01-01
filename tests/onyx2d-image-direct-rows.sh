#!/bin/sh
# Host test, needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-image-direct-rows.sh
set -eu

tests=$(dirname "$0")
context="$tests/../Onyx2D/O2Context_builtin.m"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

{
    sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' "$tests/../Onyx2D/O2Image.m"
    sed -n '/^const void \*O2ImageGetRow(/,/^}$/p' "$tests/../Onyx2D/O2Image.m"
} >"$out/rows.inc"
{
    sed -n '/^static const uint8_t kO2SwapTbl\[16\] = {$/,/^};$/p' "$context"
    sed -n '/^ONYX2D_STATIC BOOL drawImagePixelForPixel(/,/^}$/p' "$context"
} >"$out/draw.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -Wno-unused -fsanitize=address,undefined \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-direct-rows.m" -lobjc -lm
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
