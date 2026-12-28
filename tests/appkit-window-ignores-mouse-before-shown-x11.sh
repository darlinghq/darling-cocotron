#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Darling contributors
#
# Driver of appkit-window-ignores-mouse-before-shown: clicks with XTest on $DISPLAY where the test asks for it. The test
# is about window managers that frame windows, xfwm4 above all; it passes without a window manager too. Usage:
#   appkit-window-ignores-mouse-before-shown-x11.sh <command that runs appkit-window-ignores-mouse-before-shown>
# Needs a C compiler with the Xlib and XTest headers (the injector).
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cc -o "$work/xptr" "$(dirname "$0")/x11-xtest-pointer.c" -lX11 -lXtst || { echo "FAIL: cannot build the pointer injector"; exit 1; }

result=
while read -r line; do
    if read -r _ x y < <(grep '^CLICK ' <<< "$line"); then
        "$work/xptr" 100 "m:$x:$y" b:1:1 b:1:0
    else
        echo "$line"
        result=$line
    fi
done < <("$@" 2>/dev/null < /dev/null)
[ "$result" = "ALL PASSED" ]
