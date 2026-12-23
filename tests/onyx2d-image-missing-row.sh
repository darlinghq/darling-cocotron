#!/bin/sh
# Host test, needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-image-missing-row.sh
set -eu

tests=$(dirname "$0")
source="$tests/../Onyx2D/O2Image.m"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

{
    sed -n '/^static inline [A-Za-z0-9_]* RI_INT_CLAMP(.*{$/,/^}$/p' "$tests/../Onyx2D/include/Onyx2D/VGmath.h"
    sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC const uint8_t \*scanlineOrBlank(.*{$/,/^}$/p' "$source"
    sed -n '/^static inline BOOL imageSkipsAlpha(.*{$/,/^}$/p' "$source"
    for name in O2ImageRead_G1_to_argb8u O2ImageRead_G1_to_A8 O2ImageRead_G8_to_A8 O2ImageRead_G8_to_argb8u \
        O2ImageRead_A8_to_argb8u O2ImageRead_GA88_to_argb8u O2ImageRead_RGBA8888_to_argb8u \
        O2ImageRead_ABGR8888_to_argb8u O2ImageRead_BGRA8888_to_argb8u readBGRA8888Unpremultiplied \
        O2ImageRead_RGB888_to_argb8u O2ImageRead_BGRX8888_to_argb8u O2ImageRead_XRGB8888_to_argb8u \
        O2ImageRead_G3B5X1R5G2_to_argb8u O2ImageRead_RGBA4444_to_argb8u O2ImageRead_BARG4444_to_argb8u \
        O2ImageRead_RGBA2222_to_argb8u O2ImageRead_I8_to_argb8u; do
        # not the forward declarations, which end in a semicolon
        sed -n "/^[A-Za-z0-9_ ]*\*$name(.*[^;]\$/,/^}\$/p" "$source"
    done
} >"$out/readers.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -fsanitize=address,undefined -fno-sanitize=function \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-missing-row.m" -lobjc
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
