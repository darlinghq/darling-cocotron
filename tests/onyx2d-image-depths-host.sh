#!/bin/sh
# Copyright (C) 2026 Lubos Dolezel
# SPDX-License-Identifier: GPL-3.0-only
set -eu

tests=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
awk '/^typedef struct o2jpg_error_mgr/ {copy=1} /^BOOL O2JPEGGetHeader/ {copy=0}
     /^#define O2JPEG_MAX_PIXELS/ {copy=1} /^- initWithDataProvider:/ {copy=0} copy {print}' \
    "$tests/../Onyx2D/O2ImageDecoder_JPEG_libjpeg.m" >"$scratch/jpeg.inc"
"${CC:-clang}" -std=c99 -g -O2 -Wall -Wextra -fsanitize=address,undefined \
    -fno-sanitize-recover=all -no-pie -I"$scratch" "$tests/onyx2d-image-depths.c" -lpng -lz -ltiff -ljpeg -lm -o "$scratch/depths"
export ASAN_OPTIONS=${ASAN_OPTIONS:-allocator_may_return_null=1:max_allocation_size_mb=256}
if ! "$scratch/depths" "$scratch/matrix.tif" "$@" 2>"$scratch/errors"; then
    tail -n 40 "$scratch/errors"
    exit 1
fi
