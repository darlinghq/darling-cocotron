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
    sed -n '/^ONYX2D_STATIC_INLINE uint8_t blankSample(/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC const uint8_t \*scanlineOrBlank(.*{$/,/^}$/p' "$source"
    sed -n '/^static inline BOOL imageSkipsAlpha(.*{$/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC_INLINE int smallGrayAtColumn(/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC O2argb8u \*readSmallGray_argb8u(/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC uint8_t \*readSmallGray_A8(/,/^}$/p' "$source"
    sed -n '/^typedef struct {$/{:a;N;/\n}[^\n]*;$/!ba;/} O2WideLayout;$/p}' "$source"
    echo 'static BOOL wideLayout(O2WideLayout *, size_t, size_t, id, O2BitmapInfo);'
    for name in 'float wideComponent(' 'O2argb32f \*readWide_argb32f(' 'inline uint32_t grayWord(' \
        'O2argb8u \*readWide_argb8u(' 'uint8_t \*readGray16_A8('; do
        sed -n "/^static $name.*[^;]\$/,/^}\$/p" "$source"
    done
    for name in O2ImageRead_G1_to_argb8u O2ImageRead_G1_to_A8 O2ImageRead_G8_to_A8 O2ImageRead_G8_to_argb8u \
        O2ImageRead_A8_to_argb8u O2ImageRead_GA88_to_argb8u O2ImageRead_RGBA8888_to_argb8u \
        O2ImageRead_ABGR8888_to_argb8u O2ImageRead_BGRA8888_to_argb8u readBGRA8888Unpremultiplied \
        O2ImageRead_RGB888_to_argb8u O2ImageRead_BGRX8888_to_argb8u O2ImageRead_XRGB8888_to_argb8u \
        O2ImageRead_G3B5X1R5G2_to_argb8u O2ImageRead_RGBA4444_to_argb8u O2ImageRead_BARG4444_to_argb8u \
        O2ImageRead_RGBA2222_to_argb8u O2ImageRead_I8_to_argb8u; do
        # not the forward declarations, which end in a semicolon
        sed -n "/^[A-Za-z0-9_ ]*\*$name(.*[^;]\$/,/^}\$/p" "$source"
    done
    # the edge readers that resampling goes through
    echo 'static void'
    sed -n '/^O2ImageReadTileSpanExtendEdge_largb8u_PRE(/,/^}$/p' "$source"
    echo 'static const O2argb8u *'
    sed -n '/^O2ImageReadRowSlice_largb8u_PRE(/,/^}$/p' "$source"
} >"$out/readers.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -I"$tests/../Onyx2D" -fsanitize=address,undefined -fno-sanitize=function \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-missing-row.m" -lobjc
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
