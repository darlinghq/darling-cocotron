#!/usr/bin/env bash
# Copyright (C) 2026 Lubos Dolezel
#
# Host test: after each of thousands of random changes to a tree of views and constraints, the layout engine that keeps
# what it built gives its solver exactly the constraints of one that reads everything again, and finds the same frames.
# Built with the address and undefined behaviour sanitizers from CoreAutoLayout's own sources and GNUstep's Foundation.
# Usage: coreautolayout-engine-host.sh [source tree] [runs] [steps] [first seed]   (CLANG selects the compiler)
# Exits with 77 where clang or GNUstep Base are missing.
set -euo pipefail
S=$(cd "${1:-$(dirname "$0")/..}" && pwd)
shift || true
H=$S/tests/coreautolayout-engine-host
CC=${CLANG:-clang}
if ! command -v "$CC" > /dev/null || ! command -v gnustep-config > /dev/null; then
	echo "SKIP: needs clang and GNUstep Base"
	exit 77
fi
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
# The flags GNUstep names are those of the compiler it was built with; these are what its headers and runtime need.
flags=()
for flag in $(gnustep-config --objc-flags); do
	case $flag in
	-D*|-I*|-fobjc-runtime=*|-fconstant-string-class=*|-fexceptions|-fobjc-exceptions) flags+=("$flag") ;;
	esac
done
headers=$(gcc -print-file-name=include 2> /dev/null || true)
if [ -d "$headers/objc" ]; then flags+=(-idirafter "$headers"); fi
sanitize=(-g -O1 -fsanitize=address,undefined -fno-sanitize-recover=undefined)
flags+=(-include "$H/shim/prefix.h" -I"$H/shim" -I"$H" -I"$S/AppKit/include" -I"$S/CoreAutoLayout" -w "${sanitize[@]}")
"$CC" "${flags[@]}" -c "$S/CoreAutoLayout/NSLayoutConstraint.m" -o "$T/constraint.o"
"$CC" "${flags[@]}" -c "$S/CoreAutoLayout/NSLayoutAnchor.m" -o "$T/anchor.o"
# C++ alone: an Objective-C++ file with this runtime catches no C++ exception.
"$CC" -std=c++14 "${sanitize[@]}" -I"$S/CoreAutoLayout" -c "$S/CoreAutoLayout/DarlingLayoutCatch.cpp" -o "$T/catch.o"
"$CC" --driver-mode=g++ -std=c++14 "${flags[@]}" "$S/tests/coreautolayout-engine-host.mm" "$T"/*.o -lgnustep-base -lobjc -lm -o "$T/test"
ASAN_OPTIONS=detect_leaks=0 "$T/test" "$@"
