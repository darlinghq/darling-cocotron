#!/usr/bin/env bash
# -[NSBitmapImageRep representationUsingType:properties:] and +TIFFRepresentationOfImageRepsInArray: return nil when
# CGImageDestinationFinalize fails. The end of each method, from that call on, is cut out of NSBitmapImageRep.m and
# compiled on the host as C, against a Finalize that says what the test tells it to.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
source=$root/AppKit/NSBitmapImageRep.m
awk '/CGImageDestinationFinalize\(dest\)/ { n++; on = 1; print "static void *tail" n "(void *dest, void *result) {" }
     on { print } on && /^}/ { on = 0 }' "$source" > "$temp/tails.inc"
[ "$(grep -c '^static void \*tail' "$temp/tails.inc")" = 2 ] ||
    { echo "FAIL: not two CGImageDestinationFinalize calls in $source"; exit 1; }
cat > "$temp/probe.c" <<'PROBE'
#include <stdio.h>
#define nil ((void *) 0)
typedef int BOOL;
static BOOL finalizes;
static int releases;
static BOOL CGImageDestinationFinalize(void *dest) { (void) dest; return finalizes; }
static void CFRelease(void *object) { (void) object; releases++; }
#include "tails.inc"

int main(void) {
    static void *(*const tails[2])(void *, void *) = {tail1, tail2};
    int dest, result, failures = 0, checks = 0;
    for (int i = 0; i < 2; i++) {
        for (finalizes = 0; finalizes < 2; finalizes++) {
            releases = 0;
            void *got = tails[i](&dest, &result);
            int ok = got == (finalizes ? (void *) &result : nil) && releases == 1;
            printf("%s method %d, Finalize %s: %s, %d releases\n", ok ? "ok  " : "FAIL", i + 1,
                   finalizes ? "succeeds" : "fails", got == nil ? "nil" : "data", releases);
            failures += !ok;
            checks++;
        }
    }
    return failures != 0 || checks != 4;
}
PROBE
cc -Wall -I"$temp" "$temp/probe.c" -o "$temp/probe"
"$temp/probe"
echo "PASS: bitmap representation after a failed Finalize"
