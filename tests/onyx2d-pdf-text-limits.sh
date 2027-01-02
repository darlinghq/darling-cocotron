#!/bin/sh
# Host test that the work of parsing a PDF document is
# limited. Needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/onyx2d-pdf-text-limits.sh
set -eu

tests=$(dirname "$0")
onyx=$tests/../Onyx2D
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

scanner=$onyx/O2PDFScanner.m
{
    sed -n '/^static O2PDFObject \*integerObject(/,/^}$/p' "$scanner"
    sed -n '/^static BOOL O2PDFTakeBytes(/,/^}$/p' "$scanner"
    sed -n '/^#define O2PDF_KEYWORD_LIMIT /p' "$scanner"
    sed -n '/^static BOOL O2PDFScanToken(/,/^}$/p' "$scanner"
    sed -n '/^static BOOL O2PDFScanObjectIn(/,/^}$/p' "$scanner"
    sed -n '/^#define O2PDF_NESTING_LIMIT /p' "$scanner"
    sed -n '/^static BOOL O2PDFParseObjectIn(/,/^}$/p' "$scanner"
    sed -n '/^BOOL O2PDFParseObject(/,/^}$/p' "$scanner"
    sed -n '/^static BOOL O2PDFScanIntegerIn(/,/^}$/p' "$scanner"
    sed -n '/^BOOL O2PDFScanInteger(/,/^}$/p' "$scanner"
} >"$out/scan.inc"
sed -n '/^- (BOOL) scanStream: /,/^}$/p' "$scanner" >"$out/content.inc"
sed -n -e '/^#define O2PDF_DEPTH_LIMIT /p' -e '/^#define O2PDF_SCAN_FACTOR /p' -e '/^#define O2PDF_STREAM_FACTOR /p' "$onyx/O2PDFxref.m" >"$out/depth.inc"
for method in '(void) shareLimitsOf: ' '(BOOL) takeStringBytes: ' '(BOOL) takeScannedBytes: ' \
    '(BOOL) allowScanOf: ' '(BOOL) mayDecodeObjectStream: ' '(void) reachLimit ' '(BOOL) limitReached ' '(O2PDFObject \*) objectNumber: (O2PDFInteger) number$' \
    '(O2PDFObject \*) objectAtNumber: (O2PDFInteger) number$'; do
    sed -n "/^- $method/,/^}\$/p" "$onyx/O2PDFxref.m"
done >"$out/xref.inc"
: >"$out/entry-hash.inc"
clang -x objective-c -fobjc-runtime=gcc -fobjc-exceptions -g -O1 -Wno-objc-root-class -Wno-deprecated-objc-isa-usage \
    -Wno-incomplete-implementation -Wno-objc-method-access -I"$out" -I"$tests" -o "$out/test" \
    "$tests/onyx2d-pdf-text-limits.m" -lobjc

"$out/test" && echo "PASS"
