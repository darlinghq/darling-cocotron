#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/coretext-color-font-fallback.c in Darling with a fontconfig configuration that lists
# only the four fonts of generate-color-fallback-fonts.py (committed in coretext-color-font-fallback-fonts/)
# and ranks the colour bitmap font first. Usage:
#   coretext-color-font-fallback.sh <command that runs coretext-color-font-fallback>
# fontconfig runs on the host side of the process, so FONTCONFIG_FILE is a host path.
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
work=$(mktemp -d /tmp/color-font-fallback.XXXXXX)
trap 'rm -rf "$work"' EXIT
cat > "$work/fonts.conf" <<CONF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
	<dir>$dir/coretext-color-font-fallback-fonts</dir>
	<cachedir>$work/cache</cachedir>
	<match target="pattern">
		<edit name="family" mode="prepend_first"><string>DarlingFallbackBitmap</string></edit>
	</match>
</fontconfig>
CONF
export FONTCONFIG_FILE="$work/fonts.conf"
out=$("$@" 2>&1)
status=$?
echo "$out"
if echo "$out" | grep -q '^SKIP'; then
	echo "FAIL: the configuration did not provide the test fonts"
	exit 1
fi
exit $status
