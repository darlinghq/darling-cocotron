#!/bin/sh
# Host test, needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-image-creation.sh
set -eu

tests=$(dirname "$0")
source="$tests/../Onyx2D/O2Image.m"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The initializer every image goes through; the harness has no NSString.
{
    sed -n '/^- (BOOL) mayBeEmpty {$/,/^}$/p' "$source"
    sed -n '/^- initWithWidth: (size_t) width$/,/^}$/p' "$source"
} | sed 's/@"/"/g' >"$out/init.inc"
sed -n '/^- (BOOL) mayBeEmpty {$/,/^}$/p' "$tests/../Onyx2D/O2Surface.m" >"$out/surface.inc"
sed -n '/^- (void) drawImage: (O2Image \*) image inRect: (O2Rect) rect {$/,/^}$/p' \
    "$tests/../Onyx2D/O2Context_builtin.m" >"$out/draw.inc"
{
    sed -n '/^size_t O2ImageGetWidth(/,/^}$/p' "$source"
    sed -n '/^size_t O2ImageGetHeight(/,/^}$/p' "$source"
} >"$out/size.inc"
sed -n '/^O2ImageRef O2ImageCreate(size_t/,/^}$/p' "$source" >"$out/create.inc"
{
    sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC_INLINE uint8_t blankSample(/,/^}$/p' "$source"
    sed -n '/^ONYX2D_STATIC const uint8_t \*scanlineOrBlank(.*{$/,/^}$/p' "$source"
    sed -n '/^static inline uint32_t grayWord(/,/^}$/p' "$source"
    sed -n '/^O2argb8u \*O2ImageRead_G8_to_argb8u(/,/^}$/p' "$source"
    sed -n '/^static inline [A-Za-z0-9_]* RI_\(MIN\|MAX\|INT_CLAMP\)(.*{$/,/^}$/p' \
        "$tests/../Onyx2D/include/Onyx2D/VGmath.h"
    echo 'static void'
    sed -n '/^O2ImageReadTileSpanExtendEdge_largb8u_PRE(/,/^}$/p' "$source"
} >"$out/readers.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -fsanitize=address,undefined \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-creation.m" -lobjc
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
