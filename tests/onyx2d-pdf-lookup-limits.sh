#!/bin/sh
# Host test that the work of looking up the numbered objects of a PDF document is
# limited. Needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-pdf-lookup-limits.sh
set -eu

tests=$(dirname "$0")
onyx=$tests/../Onyx2D
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

sed -n '/^- (NSUInteger) hash {$/,/^}$/p' "$onyx/O2PDFxrefEntry.m" >"$out/entry-hash.inc"
for method in '(O2PDFxrefEntry \*) entryWithNumber: (O2PDFInteger) number$' \
    '(O2PDFObject \*) objectNumber: (O2PDFInteger) number$' '(void) addEntry: (O2PDFxrefEntry \*) entry {$'; do
    sed -n "/^- $method/,/^}\$/p" "$onyx/O2PDFxref.m"
done >"$out/xref.inc"
clang -x objective-c -fobjc-runtime=gcc -fobjc-exceptions -g -O1 -Wno-objc-root-class -Wno-deprecated-objc-isa-usage \
    -Wno-incomplete-implementation -Wno-objc-method-access -I"$out" -I"$tests" -o "$out/test" \
    "$tests/onyx2d-pdf-lookup-limits.m" -lobjc

"$out/test" && echo "PASS"
