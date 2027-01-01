#!/usr/bin/env bash
# Copyright (C) 2026 Lubos Dolezel
#
# Build a host program with the selected CoreAutoLayout sources and GNUstep Base.
set -euo pipefail
S=$(cd "$1" && pwd)
program=$2
output=$3
shift 3
H=$(cd "$(dirname "$0")" && pwd)
CC=${CLANG:-clang}
if ! command -v "$CC" > /dev/null || ! command -v gnustep-config > /dev/null; then
    echo "SKIP: needs clang and GNUstep Base"
    exit 77
fi
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
flags=()
for flag in $(gnustep-config --objc-flags); do
    case $flag in
        -D*|-I*|-fobjc-runtime=*|-fconstant-string-class=*|-fexceptions|-fobjc-exceptions) flags+=("$flag") ;;
    esac
done
headers=$(gcc -print-file-name=include 2> /dev/null || true)
if [ -d "$headers/objc" ]; then flags+=(-idirafter "$headers"); fi
flags+=(-include "$H/shim/prefix.h" -I"$H/shim" -I"$H" -I"$S/AppKit/include" -I"$S/CoreAutoLayout")
"$CC" "${flags[@]}" "$@" -c "$S/CoreAutoLayout/NSLayoutConstraint.m" -o "$T/constraint.o"
"$CC" "${flags[@]}" "$@" -c "$S/CoreAutoLayout/NSLayoutAnchor.m" -o "$T/anchor.o"
"$CC" -std=c++14 "$@" -I"$S/CoreAutoLayout" -c "$S/CoreAutoLayout/DarlingLayoutCatch.cpp" -o "$T/catch.o"
"$CC" --driver-mode=g++ -std=c++14 "${flags[@]}" "$@" "$program" "$T"/*.o -lgnustep-base -lobjc -lm -o "$output"
