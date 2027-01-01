#!/bin/sh
# Host test: O2TIFFImageDirectory.m includes the host's <tiffio.h> as on Linux, and only that header. Mageia's
# tiffconf.h cannot find its architecture's header when __linux__ is not defined (darlinghq/darling#891).
# usage: sh tests/onyx2d-tiff-host-header.sh     (needs clang)
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
mkdir "$tmp/Foundation" "$tmp/Onyx2D"
for header in Foundation/NSDebug Onyx2D/O2Decoder_TIFF Onyx2D/O2ImageSource Onyx2D/O2LZW Onyx2D/O2TIFFImageDirectory elfcalls; do
	: > "$tmp/$header.h"
done
echo '#define LIBTIFF_PRESENT 1' > "$tmp/Onyx2D/O2Defines_libtiff.h"
printf '#ifndef __linux__\n#error tiffio.h does not see __linux__\n#endif\n#define TIFFIO_SEEN\n' > "$tmp/tiffio.h"
{
	sed '/^#undef uint64/q' "$root/Onyx2D/O2TIFFImageDirectory.m"
	sed '1,/^#undef uint64/d;/^\/\/ TIFF Reader/,$d' "$root/Onyx2D/O2TIFFImageDirectory.m"
	printf '#ifdef __linux__\n#error __linux__ stays defined after tiffio.h\n#endif\n#endif\n#ifndef TIFFIO_SEEN\n#error tiffio.h is not included\n#endif\n'
} > "$tmp/test.m"
clang -target x86_64-apple-darwin20 -DDARLING -nostdinc -I "$tmp" -E "$tmp/test.m" > /dev/null
echo "PASS: only tiffio.h sees __linux__"
