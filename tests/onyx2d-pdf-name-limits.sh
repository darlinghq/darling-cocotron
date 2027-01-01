#!/bin/sh
# Host test that the work of reading the names of a PDF document is limited. Needs
# clang and the GNU Objective-C runtime (libobjc): sh tests/onyx2d-pdf-name-limits.sh
set -eu

tests=$(dirname "$0")
source=$tests/../Onyx2D/O2PDFDictionary.m
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

sed -n '/^#import <string.h>$/,/^BOOL O2PDFIsEqualCString(/p' "$source" | sed '1d;$d' >"$out/hash.inc"
sed -n '/^typedef struct {$/,/^@interface O2PDFDictionary (O2PDFSortedEntries)$/p' "$source" | sed '$d' >"$out/sort.inc"
{
    sed -n '/^- (void) setParsedObjectForKey: /,/^}$/p' "$source"
    sed -n '/^- (BOOL) hasDoubledKey: /,/^}$/p' "$source"
    sed -n '/^- (BOOL) hasLeftOutName {$/,/^}$/p' "$source"
    sed -n '/^- (O2PDFDictionaryEntry \*) copySortedEntries: (NSUInteger \*) countp {$/,/^}$/p' "$source"
    sed -n '/^- (void) applyFunction: /,/^}$/p' "$source"
    sed -n '/^- (void) setObjectForKey: (const char \*) key value: (O2PDFObject \*) object {$/,/^}$/p' "$source"
    sed -n '/^- (O2PDFObject \*) objectForCStringKey: (const char \*) key {$/,/^}$/p' "$source"
} >"$out/dictionary.inc"
defines=
if grep -q O2PDFSipHash "$out/hash.inc"; then
    defines=-DHAVE_SIPHASH
fi
clang -x objective-c -fobjc-runtime=gcc -g -O1 -Wno-objc-root-class $defines -I"$out" -o "$out/test" \
    "$tests/onyx2d-pdf-name-limits.m" -lobjc

failed=0
"$out/test" || failed=1
if [ "$("$out/test" hash)" = "$("$out/test" hash)" ]; then
    echo "FAIL work limit"
    failed=1
fi
[ "$failed" = 0 ] && echo "PASS"
exit "$failed"
