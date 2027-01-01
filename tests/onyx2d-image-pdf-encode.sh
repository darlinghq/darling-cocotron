#!/bin/sh
# Host test, needs clang, zlib and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-image-pdf-encode.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

{
    sed -n '/^static void appendImageData(/,/^}$/p' "$tests/../Onyx2D/O2Image+PDF.m"
    sed -n '/^- (O2PDFObject \*) encodeReferenceWithContext:/,/^}$/p' "$tests/../Onyx2D/O2Image+PDF.m"
} >"$out/encode.inc"
{
    sed -n '/^ONYX2D_STATIC_INLINE const void \*scanlineAtY(.*{$/,/^}$/p' "$tests/../Onyx2D/O2Image.m"
    sed -n '/^const void \*O2ImageGetRow(/,/^}$/p' "$tests/../Onyx2D/O2Image.m"
} >"$out/rows.inc"
sed -n '/^static bool copyEncoderSamples(/,$p' "$tests/../Onyx2D/O2EncoderPixels.m" >"$out/pixels.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -fsanitize=address,undefined \
    -no-pie -fno-sanitize=function -fno-sanitize-recover=all -I"$out" -o "$out/test" "$tests/onyx2d-image-pdf-encode.m" \
    -lobjc -lz
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
# One case asks for a row no allocator gives, and needs NULL back.
ASAN_OPTIONS=detect_leaks=0:allocator_may_return_null=1 "$out/test"
