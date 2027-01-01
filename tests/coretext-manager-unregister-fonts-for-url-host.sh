#!/bin/sh
# Host test of the function alone, needs clang and the GNU Objective-C runtime (libobjc):
# sh tests/coretext-manager-unregister-fonts-for-url-host.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

if grep -q '^NOT_IMPLEMENTED(CTFontManagerUnregisterFontsForURL)' "$tests/../CoreText/CTNotImplemented.c"; then
    echo "FAIL: CTFontManagerUnregisterFontsForURL is still the stub that aborts"
    exit 1
fi
sed -n '/^bool CTFontManagerUnregisterFontsForURL(/,/^}$/p' "$tests/../CoreText/CTFontManager.m" >"$out/function.inc"
grep -q O2FontUnregisterFontFiles "$out/function.inc"
clang -x objective-c -fobjc-runtime=gcc -g -O2 -Wall -Wno-objc-root-class -fsanitize=address,undefined \
    -fno-sanitize=function -fno-sanitize-recover=all -I"$out" -o "$out/test" \
    "$tests/coretext-manager-unregister-fonts-for-url-host.m" -lobjc
# libobjc never frees its own start-up tables, which LeakSanitizer would report.
ASAN_OPTIONS=detect_leaks=0 "$out/test"
