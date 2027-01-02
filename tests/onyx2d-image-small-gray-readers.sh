#!/bin/sh
# Host test, needs clang: sh tests/onyx2d-image-small-gray-readers.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

for start in 'const void \*scanlineAtY(' 'uint8_t blankSample(' 'const uint8_t \*scanlineOrBlank(' \
    'int smallGrayAtColumn(' 'O2argb8u \*readSmallGray_argb8u(' \
    'uint8_t \*readSmallGray_A8('; do
    sed -n "/^ONYX2D_STATIC[A-Z_]* $start.*{\$/,/^}\$/p" "$tests/../Onyx2D/O2Image.m"
done >"$out/readers.inc"
clang -g -O2 -Wall -I"$tests/../Onyx2D" -fsanitize=address,undefined -fno-sanitize-recover=all -I"$out" -o "$out/test" \
    "$tests/onyx2d-image-small-gray-readers.c"
"$out/test"
