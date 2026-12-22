#!/bin/sh
# Host test, needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-image-creation.sh
set -eu

tests=$(dirname "$0")
source="$tests/../Onyx2D/O2Image.m"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The initializer every image goes through; the harness has no NSString.
sed -n '/^- initWithWidth: (size_t) width$/,/^}$/p' "$source" | sed 's/@"/"/g' >"$out/init.inc"
{
    sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' "$source"
    sed -n '/^O2argb8u \*O2ImageRead_G8_to_argb8u(/,/^}$/p' "$source"
} >"$out/readers.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -fsanitize=address,undefined \
    -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-creation.m" -lobjc
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
