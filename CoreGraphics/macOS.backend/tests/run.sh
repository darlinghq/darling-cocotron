#!/bin/sh
# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Host tests of the plain C part of the macOS backend. usage: run.sh [test_name ...]   (default: every test_*.c)
# DH_INCLUDE: the directory with darlinghost.h (default: the one of the Darling tree this is a submodule of).
here=$(cd "$(dirname "$0")" && pwd)
SRC=${SRC:-$here/..} # the sources under test
DH_INCLUDE=${DH_INCLUDE:-$here/../../../../../../src/desktop-integration/darlinghost/include}
[ -f "$DH_INCLUDE/darlinghost.h" ] || { echo "run.sh: set DH_INCLUDE to the directory with darlinghost.h" >&2; exit 2; }
out=$(mktemp -d) || exit 2
trap 'rm -rf "$out"' EXIT
CC=${CC:-cc}
flags="-std=gnu11 -O1 -g -Wall -Wextra -Werror -Wno-unused-parameter -I$SRC -I$here -I$DH_INCLUDE"
sources="$SRC/CGSMacOSGeom.c"
for f in CGSMacOSEvent CGSMacOSPresent CGSMacOSHost; do [ -f "$SRC/$f.c" ] && sources="$sources $SRC/$f.c"; done
tests=${*:-$(cd "$here" && ls test_*.c | sed 's/\.c$//')}
status=0
for t in $tests; do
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
    eval "$CC $flags $extra -o \"$out/$t\" \"$here/$t.c\" $sources -lpthread -lm" || { echo "FAIL (build) $t"; status=1; continue; }
    if (ulimit -t 60 2>/dev/null; "$out/$t"); then echo "ok   $t"; else echo "FAIL $t"; status=1; fi
done
exit $status
