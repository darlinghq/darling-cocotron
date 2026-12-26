#!/bin/sh
# Host test, needs clang and the libpng headers: sh tests/onyx2d-png-truncated.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# The decoder is plain C apart from its @try, which the host build drops.
sed -n '/^typedef struct png_data_t/,/^#else$/p' \
    "$tests/../Onyx2D/O2ImageSource_PNG.m" |
    sed -e '$d' -e 's/@try/if (1)/' -e 's/@catch (NSException \*ex)/else if (0)/' \
        >"$out/load_png_image.inc"
clang -g -O2 -Wall -fsanitize=address,undefined -fno-sanitize-recover=all \
    -I"$out" -o "$out/test" "$tests/onyx2d-png-truncated.c" \
    -Wl,--wrap=png_read_png,--wrap=png_get_rows,--wrap=png_get_rowbytes -lpng -lz
# No test may commit gigabytes: a larger allocation returns NULL instead.
export ASAN_OPTIONS=allocator_may_return_null=1:max_allocation_size_mb=1024
# libpng prints a line for every rejected prefix; show the rest on failure.
"$out/test" 2>"$out/log" || { grep -v '^libpng ' "$out/log" | head -n 40; exit 1; }
