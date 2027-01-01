#!/bin/sh
# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Host tests of the AppKit macOS backend: the plain C files, and sections of the Objective-C files that are cut out and
# compiled against stand-ins (test_*.m: they need clang and the host's Foundation, and are skipped when this is not macOS).
# usage: run.sh [test_name ...]   (default: every test_*.c and test_*.m)
here=$(cd "$(dirname "$0")" && pwd)
cg_tests=$here/../../../CoreGraphics/macOS.backend/tests # check.h and mutate.py are shared with the CoreGraphics half
SRC=${SRC:-$here/..} # the sources under test
out=$(mktemp -d) || exit 2
trap 'rm -rf "$out"' EXIT
CC=${CC:-cc}
DH_INCLUDE=${DH_INCLUDE:-$here/../../../../../../src/desktop-integration/darlinghost/include} # darlinghost.h, and the host's own check of a menu
# SAN=address,undefined builds the tests with a sanitizer. Every report ends the test (UBSan alone would go on and exit with 0).
flags="-std=gnu11 -O1 -g -Wall -Wextra -Werror -Wno-unused-parameter -I$SRC -I$here -I$cg_tests -I$DH_INCLUDE ${SAN:+-fsanitize=$SAN -fno-sanitize-recover=all}"
sources=""
for f in MacOSGeometry MacOSMenuTable MacOSProps; do [ -f "$SRC/$f.c" ] && sources="$sources $SRC/$f.c"; done
tests=${*:-$(cd "$here" && ls test_*.c test_*.m | sed 's/\.[cm]$//')}
status=0
for t in $tests; do
    case $t in
    *.m) continue ;;
    esac
    # A test of Objective-C source: test_X.m compiles the part of MacOSWindow.m between "#pragma mark - Order" and the
    # makeKey comment, as order.inc, against the stand-in classes the test defines (Foundation of the host only).
    if [ -f "$here/$t.m" ]; then
        [ "$(uname)" = Darwin ] || { echo "skip $t (not macOS)"; continue; }
        awk '/^#pragma mark - Order/{on=1} /^\/\/ Interface v1 has no request/{on=0} on' "$SRC/MacOSWindow.m" > "$out/order.inc"
        [ -s "$out/order.inc" ] || { echo "ERROR (no Order section) $t"; status=1; continue; }
        awk '/^\/\/ The host.s keyboard focus reaches/{on=1} /^\/\/ A new scale is acted on/{on=0} on' "$SRC/MacOSWindowEvents.m" > "$out/focus.inc"
        awk '/^- \(void\) windowDestroyed:/{on=1} /^\/\/ The windows are numbered/{on=0} /^#pragma mark - Keys/{on=1} /^#pragma mark - Clipboard/{on=0} on' "$SRC/MacOSDisplay.m" > "$out/keys.inc"
        clang ${SAN:+-fsanitize=$SAN -fno-sanitize-recover=all} -fno-objc-arc -Wall -Werror -Wno-unused-parameter -Wno-objc-method-access -Wno-incomplete-implementation -I"$SRC" -I"$out" -o "$out/$t" "$here/$t.m" "$SRC/MacOSGeometry.c" \
            -framework Foundation || { echo "ERROR (build) $t"; status=1; continue; }
        (ulimit -t 60 2>/dev/null; "$out/$t")
        rc=$?
        if [ $rc -eq 0 ]; then echo "ok   $t"; elif [ $rc -eq 1 ]; then echo "FAIL $t"; status=1; else echo "ERROR ($rc) $t"; status=1; fi
        continue
    fi
    [ -f "$here/$t.c" ] || continue
    $CC $flags -o "$out/$t" "$here/$t.c" $sources -lpthread -lm || { echo "ERROR (build) $t"; status=1; continue; }
    # FAIL: the test ran and reported a failed check (exit 1). ERROR: a signal, a timeout or a build error, which proves
    # nothing and is never counted as a failure the tests found.
    (ulimit -t 60 2>/dev/null; "$out/$t")
    rc=$?
    if [ $rc -eq 0 ]; then echo "ok   $t"; elif [ $rc -eq 1 ]; then echo "FAIL $t"; status=1; else echo "ERROR ($rc) $t"; status=1; fi
done
exit $status
