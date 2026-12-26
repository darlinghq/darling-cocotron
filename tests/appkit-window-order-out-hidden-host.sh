#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-only
# Ancillary test tooling, GPL-3.0; the patched cocotron sources keep their own licence.
# Runs the real deactivation and activation methods and the real code that takes a window off screen (the
# NSWindowOut branch of -orderWindow:relativeTo:, -setIsVisible: and the end of a sheet) of AppKit/NSWindow.m on
# the host against a mock window (no Foundation, no display).
# Usage: tests/appkit-window-order-out-hidden-host.sh [OBJC_PREFIX]
#   Environment: CC (default clang), OBJC_RUNTIME (default gcc), OBJC_LIBS (default "-lobjc -lpthread"),
#   OBJC_CFLAGS, APPKIT_SRC_DIR (another copy of AppKit/, to check the test fails there).
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
src=${APPKIT_SRC_DIR:-$root/AppKit}
prefix_flags=()
[ $# -ge 1 ] && prefix_flags=(-I"$1/include" -L"$1/lib")
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

awk '/^- \((void|BOOL)\) (_isHiddenForDeactivation|_showForActivation|_hideForDeactivation|_forcedHideForDeactivation|setIsVisible:|_detachSheetContextAnimateAndOrderOut)[ {]/ {on=1; n++}
     on {print; if (/^}/) on=0}
     END {exit n != 6}' "$src/NSWindow.m" >"$temp/methods.inc" ||
    { echo "FAIL: window methods not found in NSWindow.m; update $0" >&2; exit 1; }
awk '/^    case NSWindowOut:/ {on=1; found=1} on {print} on && /^        break;/ {on=0}
     END {exit !found}' "$src/NSWindow.m" >"$temp/order-out.inc" ||
    { echo "FAIL: no case NSWindowOut in NSWindow.m; update $0" >&2; exit 1; }

# shellcheck disable=SC2086
${CC:-clang} -x objective-c -fobjc-runtime="${OBJC_RUNTIME:-gcc}" -fno-objc-arc -O2 \
    -Wall -Wno-objc-root-class -Wno-switch ${OBJC_CFLAGS:-} \
    -DMETHODS_INC="\"$temp/methods.inc\"" -DORDER_OUT_INC="\"$temp/order-out.inc\"" \
    "${prefix_flags[@]}" "$root/tests/appkit-window-order-out-hidden-host.m" ${OBJC_LIBS:--lobjc -lpthread} \
    -o "$temp/order-out-hidden"
"$temp/order-out-hidden"
