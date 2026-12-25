#!/bin/sh
# Host test, needs clang: sh tests/onyx2d-image-scanline.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' \
    "$tests/../Onyx2D/O2Image.m" >"$out/scanline_at_y.inc"
clang -g -O2 -Wall -fsanitize=address,undefined -fno-sanitize-recover=all \
    -I"$out" -o "$out/test" "$tests/onyx2d-image-scanline.c"
"$out/test"
