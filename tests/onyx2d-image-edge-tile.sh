#!/bin/sh
# Host test, needs clang: sh tests/onyx2d-image-edge-tile.sh
set -eu

tests=$(dirname "$0")
source="$tests/../Onyx2D/O2Image.m"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The clamping helpers, the two readers and both tile span functions.
{
    sed -n '/^static inline [A-Za-z0-9_]* RI_\(MIN\|MAX\|INT_CLAMP\)(.*{$/,/^}$/p' \
        "$tests/../Onyx2D/include/Onyx2D/VGmath.h"
    for start in 'const void \*scanlineAtY(' 'uint8_t blankSample(' 'const uint8_t \*scanlineOrBlank(' 'O2argb8u \*O2ImageRead_G1_to_argb8u('; do
        sed -n "/^ONYX2D_STATIC[A-Z_]* $start.*{\$/,/^}\$/p" "$source"
    done
    sed -n '/^static inline uint32_t grayWord(/,/^}$/p' "$source"
    sed -n '/^O2argb8u \*O2ImageRead_G8_to_argb8u(/,/^}$/p' "$source"
    echo 'static void'
    sed -n '/^O2ImageReadTileSpanExtendEdge_largb8u_PRE(/,/^}$/p' "$source"
    sed -n '/^void O2ImageReadTileSpanExtendEdge__largb32f_PRE(/,/^}$/p' "$source"
} >"$out/edge_tile.inc"
clang -g -O2 -Wall -fsanitize=address,undefined -fno-sanitize-recover=all \
    -I"$out" -o "$out/test" "$tests/onyx2d-image-edge-tile.c"
"$out/test"
