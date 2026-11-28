#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Checks which sizes the window of tests/appkit-window-configure-sizes.m keeps when its menu strip comes and goes,
# on a headless sway compositor (swaymsg): a floating window takes the size the application chose and the size
# the compositor chooses (swaymsg resize, also back to exactly the earlier size); a tiled window keeps the size
# the compositor gave it (xdg-shell: a configure of a tiled toplevel is binding). Usage:
#   appkit-window-configure-sizes-wayland.sh <directory> <command that runs "appkit-window-configure-sizes <directory>">
# with DARLING_APPKIT_BACKEND=wayland and WAYLAND_DISPLAY in the command's environment (the directory must be
# visible to the guest). Needs swaymsg, python3 and SWAYSOCK. Windows start floating
# (for_window [shell=".*"] floating enable).
set -u
dir=$1; shift
out=$(mktemp)
"$@" > "$out" 2>&1 < /dev/null &
pid=$!
trap 'touch "$dir/done"; kill $pid 2>/dev/null; rm -f "$out"' EXIT
for _ in $(seq 300); do grep -q '^READY' "$out" && break; sleep 0.1; done
grep -q '^READY' "$out" || { echo "FAIL: the test never became ready"; cat "$out"; exit 1; }
# the strip's height as AppKit has it (it is a measure of the style of the menu, not a number of this test)
for _ in $(seq 50); do grep -q '^STRIP ' "$out" && break; sleep 0.1; done
strip=$(sed -n 's/^STRIP \([0-9.]*\).*/\1/p' "$out" | head -1)
case $strip in ''|*[!0-9]*) echo "FAIL: the program did not say how high the strip is"; cat "$out"; exit 1;; esac

size() { # width and height of the window in sway's view
    swaymsg -t get_tree | python3 -I -c '
import json, sys
def walk(n):
    if n.get("name") == "cfg-win" and n.get("shell") == "xdg_shell":
        r = n["rect"]
        print(r["width"], r["height"])
        return True
    return any(walk(c) for c in n.get("nodes", []) + n.get("floating_nodes", []))
walk(json.load(sys.stdin))'
}
frame() { grep '^frame ' "$out" | tail -1 | cut -d' ' -f2-; }
# the window is mapped and sized once the compositor has it (a cold start of the guest can take a while)
for _ in $(seq 100); do [ -n "$(size)" ] && [ -n "$(frame)" ] && break; sleep 0.1; done
sleep 1
steps=0
go() { steps=$((steps + 1)); touch "$dir/go-$steps"; for _ in $(seq 100); do grep -q "^STEP $steps\$" "$out" && break; sleep 0.1; done; sleep 1; }
status=0
check() { # what, expected "w h"
    local s f
    s=$(size) f=$(frame)
    if [ "$s" = "$2" ] && [ "$f" = "$2" ]; then echo "PASS: $1: $2"
    else echo "FAIL: $1: sway $s, frame $f, expected $2"; status=1; fi
}

check "floating, no strip" "300 200"
go; check "floating, the strip appears" "300 $((200 + strip))"
swaymsg -q '[title="cfg-win"] resize set width 300 px height 200 px'; sleep 1
check "floating, the compositor resizes back to the earlier size" "300 200"
swaymsg -q '[title="cfg-win"] resize set width 420 px height 330 px'; sleep 1
check "floating, the compositor resizes" "420 330"
go; check "floating, the strip leaves" "420 $((330 - strip))"
swaymsg -q '[title="cfg-win"] floating disable'; sleep 1.5
# A tiled window has the size the compositor gives it (xdg-shell: binding), which can change with the menu bar's
# exclusive zone when the strip takes the menu in or out of the window: the frame must agree with the compositor,
# never be the size the window would choose (content plus the strip) when the compositor made it another one.
agree() { # what
    local s f
    s=$(size) f=$(frame)
    if [ -n "$s" ] && [ "$s" = "$f" ]; then echo "PASS: $1: $s"
    else echo "FAIL: $1: sway $s, frame $f"; status=1; fi
}
agree "tiled, no strip"
tiled=$(size)
go; agree "tiled, the strip appears"
case "$(size)" in "$tiled") ;; *) echo "note: the tiled size changed from $tiled to $(size), which the compositor decided";; esac
go; agree "tiled, the strip leaves"
swaymsg -q '[title="cfg-win"] floating enable'; sleep 1
[ $status = 0 ] || { echo "--- test output:"; grep -v "^frame " "$out"; }
exit $status
