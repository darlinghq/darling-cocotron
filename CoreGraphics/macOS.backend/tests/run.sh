#!/bin/sh
# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Host tests of the plain C part of the macOS backend, and of sections of the Objective-C files that are cut out and compiled
# against stand-ins (test_*.m, which need clang and the host's Foundation: they are skipped when this is not macOS).
# usage: run.sh [test_name ...]   (default: every test_*.c, and every test_*.m on macOS)
# DH_INCLUDE: the directory with darlinghost.h (default: the one of the Darling tree this is a submodule of).
here=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$here/..} # the sources under test
DH_INCLUDE=${DH_INCLUDE:-$here/../../../../../../src/desktop-integration/darlinghost/include}
[ -f "$DH_INCLUDE/darlinghost.h" ] || { echo "run.sh: set DH_INCLUDE to the directory with darlinghost.h" >&2; exit 2; }
out=$(mktemp -d) || exit 2
trap 'rm -rf "$out"' EXIT
CC=${CC:-cc}
# SAN=-fsanitize=thread (or address,undefined) builds the tests with a sanitizer. TSan does not see the writes of memcpy.
SAN=${SAN:+$SAN -fno-sanitize-recover=all} # every report ends the test (UBSan alone would go on and exit with 0)
flags="-std=gnu11 -O1 -g -Wall -Wextra -Werror -Wno-unused-parameter -I$SRC -I$here -I$DH_INCLUDE $SAN"
sources="$SRC/CGSMacOSGeom.c"
for f in CGSMacOSEvent CGSMacOSPresent CGSMacOSHost CGSMacOSOrder; do [ -f "$SRC/$f.c" ] && sources="$sources $SRC/$f.c"; done
tests=${*:-$(cd "$here" && ls test_*.c test_*.m | sed 's/\.[cm]$//')}
status=0
for t in $tests; do
    # A test of Objective-C source: test_X.m compiles sections of CGEvent.m and CGEventObjC.m (cut out as nochars.inc and
    # setstr.inc) against stand-ins, with the host's Foundation.
    if [ -f "$here/$t.m" ]; then
        [ "$(uname)" = Darwin ] || { echo "skip $t (not macOS)"; continue; }
        # test_post.m compiles -postScrollAction:forWindow: and -postKeyAction:forWindow: of CGSConnectionMacOS.m (post.inc).
        awk '/^\/\/ A scroll wheel event names its window/{on=1} /^- \(void\) hostEvent:/{on=0} on' "$SRC/CGSConnectionMacOS.m" > "$out/post.inc"
        # test_window.m compiles the events of the host part of CGSWindowMacOS.m (window.inc): the keys released at a loss, the
        # close of a window and the making of a new one.
        awk '/^- \(void\) invalidate \{/{on=1} /^- \(void\) dealloc/{on=0} /^\/\/ The window is made again/{on=1} /^\/\/ The frame in Cocoa global points/{on=0} /^\/\/ Every key still down is released/{on=1} /^- \(void\) connectionLost/{on=0} on' "$SRC/CGSWindowMacOS.m" > "$out/window.inc"
        # test_scrollmerge.m compiles the tables and copyMergedScroll of CGEventStream.m (merge.inc).
        es=$SRC/CGEventStream.m
        [ -f "$es" ] || es=$SRC/../CGEventStream.m
        awk '/^\/\/ What a scroll wheel event moves/{on=1} /^\/\/ Makes the event port readable/{on=0} on' "$es" > "$out/merge.inc"
        ev=$SRC/CGEvent.m; evo=$SRC/CGEventObjC.m
        [ -f "$ev" ] || ev=$SRC/../CGEvent.m
        [ -f "$evo" ] || evo=$SRC/../CGEventObjC.m
        awk '/^size_t _CGEventGetKeyCharacters/{on=1} /^CGEventRef CGEventCreateMouseEvent\(/{on=0} on' "$ev" > "$out/nochars.inc"
        awk '/^-\(void\) setUnicodeString:/{on=1} on{print} on && /^}/{exit}' "$evo" > "$out/setstr.inc"
        { [ -s "$out/nochars.inc" ] && [ -s "$out/setstr.inc" ] && [ -s "$out/post.inc" ] && [ -s "$out/window.inc" ] && [ -s "$out/merge.inc" ]; } || { echo "ERROR (sections not found) $t"; status=1; continue; }
        clang $SAN -fno-objc-arc -Wall -Werror -Wno-unused-parameter -I"$SRC" -I"$DH_INCLUDE" -I"$out" -o "$out/$t" "$here/$t.m" "$SRC/CGSMacOSEvent.c" "$SRC/CGSMacOSGeom.c" -framework Foundation || { echo "ERROR (build) $t"; status=1; continue; }
        (ulimit -t 60 2>/dev/null; "$out/$t")
        rc=$?
        if [ $rc -eq 0 ]; then echo "ok   $t"; elif [ $rc -eq 1 ]; then echo "FAIL $t"; status=1; else echo "ERROR ($rc) $t"; status=1; fi
        continue
    fi
    [ -f "$here/$t.c" ] || continue
    if grep -q fake_ "$here/$t.c"; then
        $CC $flags -shared -fPIC -o "$out/fake_dh.dylib" "$here/fake_dh.c" -lpthread || exit 2
        extra="-DFAKE_LIBRARY=\"\\\"$out/fake_dh.dylib\\\"\""
        # Same library without dh_present, for the loader test.
        $CC $flags -DFAKE_NO_PRESENT -shared -fPIC -o "$out/fake_dh_nopresent.dylib" "$here/fake_dh.c" -lpthread || exit 2
        extra="$extra -DFAKE_LIBRARY_NO_PRESENT=\"\\\"$out/fake_dh_nopresent.dylib\\\"\""
    else
        extra=""
    fi
    eval "$CC $flags $extra -o \"$out/$t\" \"$here/$t.c\" $sources -lpthread -lm" || { echo "ERROR (build) $t"; status=1; continue; }
    # FAIL: the test ran and reported a failed check (exit 1). ERROR: a signal, a timeout or a build error, which proves
    # nothing and is never counted as a failure the tests found.
    (ulimit -t 60 2>/dev/null; "$out/$t")
    rc=$?
    if [ $rc -eq 0 ]; then echo "ok   $t"; elif [ $rc -eq 1 ]; then echo "FAIL $t"; status=1; else echo "ERROR ($rc) $t"; status=1; fi
done
exit $status
