#!/bin/sh
# Host test, needs clang: sh tests/onyx2d-image-g1-readers.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

for start in 'const void \*scanlineAtY(' 'uint8_t blankSample(' 'const uint8_t \*scanlineOrBlank(' 'O2argb8u \*O2ImageRead_G1_to_argb8u(' \
    'uint8_t \*O2ImageRead_G1_to_A8('; do
    sed -n "/^ONYX2D_STATIC[A-Z_]* $start.*{\$/,/^}\$/p" "$tests/../Onyx2D/O2Image.m"
done >"$out/g1_readers.inc"
# The readers are called through the type O2Image's function pointers have.
# -fno-sanitize=function lets a reader with another signature run, so that
# AddressSanitizer reports what it does to the span.
clang -g -O2 -Wall -fsanitize=address,undefined -fno-sanitize=function \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-g1-readers.c"
"$out/test"
