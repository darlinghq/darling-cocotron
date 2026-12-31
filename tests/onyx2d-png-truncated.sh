#!/bin/sh
# Host test, needs clang and the libpng headers: sh tests/onyx2d-png-truncated.sh
set -eu

tests=$(dirname "$0")
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

clang -g -O2 -Wall -fsanitize=address,undefined -fno-sanitize-recover=all -no-pie \
    -o "$out/test" "$tests/onyx2d-png-truncated.c" -Wl,--wrap=png_get_rowbytes -lpng -lz
# No test may commit gigabytes: a larger allocation returns NULL instead.
export ASAN_OPTIONS=allocator_may_return_null=1:max_allocation_size_mb=1024
# libpng prints a line for every rejected prefix; show the rest on failure.
"$out/test" 2>"$out/log" || { grep -v '^libpng ' "$out/log" | head -n 40; exit 1; }
