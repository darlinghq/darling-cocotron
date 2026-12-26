#!/usr/bin/env bash
# Copyright (C) 2026 Lubos Dolezel
#
# Host test: every NSCompositingOperation that NSRectFillUsingOperation() and the other fill functions are given
# selects the blend mode of the same name. The translation is cut out of AppKit/NSGraphics.m and the two enums out of
# the headers. Usage: appkit-compositing-blend-modes-host.sh [source tree]   (CC selects the compiler)
set -euo pipefail
S=${1:-$(dirname "$0")/..}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
sed -n '/CGBlendMode [_A-Za-z]*(NSCompositingOperation op) {$/,/^}/p' "$S/AppKit/NSGraphics.m" > "$T/function.inc"
name=$(grep -om1 '[_A-Za-z]*(NSCompositingOperation op)' "$T/function.inc" | cut -d'(' -f1)
{
	echo '#include <stdio.h>'
	echo 'typedef unsigned long NSUInteger;'
	echo 'typedef enum {'
	sed -n '/^ *kCGBlendMode[A-Za-z]*[ ,]/s/^ *\(kCGBlendMode[A-Za-z]*\).*/\1,/p' "$S/CoreGraphics/include/CoreGraphics/CGContext.h"
	echo '} CGBlendMode;'
	echo 'typedef NSUInteger NSCompositingOperation;'
	echo 'enum {'
	sed -n 's/^ *\(NSCompositingOperation[A-Za-z]* = [0-9]*\),\{0,1\}$/\1,/p' "$S/AppKit/include/AppKit/NSGraphics.h"
	echo '};'
	grep -o '^static const NSCompositingOperation .*;' "$S/AppKit/include/AppKit/NSGraphics.h"
	cat "$T/function.inc"
	echo 'static int failures;'
	echo 'static void check(const char *name, CGBlendMode got, CGBlendMode want) {'
	echo '    if (got != want) { printf("FAIL %s: blend mode %d, want %d\n", name, got, want); failures++; }'
	echo '}'
	echo 'int main(void) {'
	for op in Clear Copy SourceOver:Normal SourceIn SourceOut SourceAtop DestinationOver DestinationIn DestinationOut \
		DestinationAtop XOR PlusDarker Highlight:Normal PlusLighter Multiply Screen Overlay Darken Lighten ColorDodge \
		ColorBurn SoftLight HardLight Difference Exclusion Hue Saturation Color Luminosity; do
		echo "    check(\"${op%:*}\", $name(NSCompositingOperation${op%:*}), kCGBlendMode${op#*:});"
	done
	echo "    check(\"29 (no operation)\", $name(29), kCGBlendModeCopy);"
	echo '    if (!failures) printf("PASS\n");'
	echo '    return failures != 0;'
	echo '}'
} > "$T/test.c"
"${CC:-cc}" -Wall -Wno-unused -fsanitize=address,undefined -o "$T/test" "$T/test.c"
"$T/test"
