#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real functions of Onyx2D/O2ImageDestination.m and the real -representationUsingType:properties: of
# AppKit/NSBitmapImageRep.m on the host, with mock encoders, once with and once without libjpeg.
# Usage: tests/onyx2d-image-destination-no-encoder-host.sh [OBJC_PREFIX]
#   Environment: CC (default clang), OBJC_RUNTIME (default gcc), OBJC_LIBS (default "-lobjc -lpthread"),
#   OBJC_CFLAGS, SRC_DIR (another cocotron tree, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${SRC_DIR:-$root}
prefix_flags=()
[ $# -ge 1 ] && prefix_flags=(-I"$1/include" -L"$1/lib")
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/^@implementation O2ImageDestination/ {on=1; found=1; next} /^@end/ {on=0} on {print} END {exit !found}' \
    "$src/Onyx2D/O2ImageDestination.m" >"$temp/destination.inc" ||
    { echo "FAIL: no O2ImageDestination implementation; update $0" >&2; exit 1; }
awk '/^static CFStringRef NSBitmapImageFileTypeUTI/ {on=1}
     /^static NSMutableDictionary \*NSBitmapImageDestinationProperties/ {on=1}
     /^\+ \(NSData \*\) representationOfImageRepsInArray:/ {on=1}
     /^- \(NSData \*\) representationUsingType:/ {on=1; found=1}
     on {print} on && /^}/ {on=0} END {exit !found}' \
    "$src/AppKit/NSBitmapImageRep.m" >"$temp/representation.inc" ||
    { echo "FAIL: no -representationUsingType: in NSBitmapImageRep.m; update $0" >&2; exit 1; }

for jpeg in -DLIBJPEG_PRESENT -ULIBJPEG_PRESENT; do
    # shellcheck disable=SC2086
    ${CC:-clang} -x objective-c -fobjc-runtime="${OBJC_RUNTIME:-gcc}" -fno-objc-arc -O2 -g -fsanitize=address,undefined \
        -Wall -Wno-objc-root-class -Wno-unused-function -fconstant-string-class=NSString ${OBJC_CFLAGS:-} "$jpeg" \
        -I"$temp" "${prefix_flags[@]}" "$root/tests/onyx2d-image-destination-no-encoder-host.m" \
        ${OBJC_LIBS:--lobjc -lpthread} -lm -o "$temp/no-encoder"
    ASAN_OPTIONS=${ASAN_OPTIONS:-detect_leaks=0:exitcode=66} "$temp/no-encoder"
done
