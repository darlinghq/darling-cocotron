#!/bin/sh
# Host test that the work of reading the cross-reference sections of a PDF document is
# limited. Needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-pdf-section-limits.sh
set -eu

tests=$(dirname "$0")
onyx=$tests/../Onyx2D
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

sed -n '/^- (NSUInteger) hash {$/,/^}$/p' "$onyx/O2PDFxrefEntry.m" >"$out/entry-hash.inc"
for method in '(O2PDFxrefEntry \*) entryWithNumber: (O2PDFInteger) number$' \
    '(void) addEntry: (O2PDFxrefEntry \*) entry {$' '(void) setPreviousTable: (O2PDFxref \*) table {$' \
    '(void) mergePreviousTables {$'; do
    sed -n "/^- $method/,/^}\$/p" "$onyx/O2PDFxref.m"
done >"$out/xref.inc"
scanner=$onyx/O2PDFScanner.m
{
    sed -n '/^static O2PDFInteger xrefStreamField(/,/^}$/p' "$scanner"
    sed -n '/^static BOOL O2PDFParse_xrefStreamAtPosition(/,/^}$/p' "$scanner"
} >"$out/stream.inc"
{
    sed -n '/^#define O2PDF_ENTRY_LIMIT /p' "$scanner"
    sed -n '/^static void O2PDFMarkPosition(/,/^}$/p' "$scanner"
    sed -n '/^BOOL O2PDFParse_xref(NSData \*data, O2PDFxref \*\*xrefp) {$/,/^}$/p' "$scanner"
} >"$out/chain.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O1 -Wno-objc-root-class -Wno-deprecated-objc-isa-usage \
    -Wno-incomplete-implementation -Wno-objc-method-access -I"$out" -I"$tests" -o "$out/test" \
    "$tests/onyx2d-pdf-section-limits.m" -lobjc

"$out/test" && echo "PASS"
