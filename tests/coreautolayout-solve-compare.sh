#!/usr/bin/env bash
# Copyright (C) 2027 Lubos Dolezel
#
# Host test: after each random change of constants, sizes and views, a layout engine that changes what it solved finds the
# same frames as one that solves everything again.
# Usage: coreautolayout-solve-compare.sh [source tree]   (CLANG selects the compiler)
# Exits with 77 where clang or GNUstep Base are missing.
set -euo pipefail
S=$(cd "${1:-$(dirname "$0")/..}" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
"$S/tests/coreautolayout-engine-host/build.sh" "$S" "$S/tests/coreautolayout-solve-compare.mm" "$T/test" \
	-O1 -g -fsanitize=address,undefined -fno-sanitize-recover=undefined -w
export ASAN_OPTIONS=detect_leaks=0
# Steps, seed, and how many stacks of four views at most. The conflicts that the engines log are expected.
for arguments in "2000 31 2 random" "1000 38 6 random" "2000 91 3 endurance"; do
	"$T/test" $arguments 2> "$T/log" || { grep -v "Unable to simultaneously satisfy" "$T/log"; echo "FAIL $arguments"; exit 1; }
done
