#!/usr/bin/env bash
# Runs tests/x11-keymap-change.c against the keymap event code of CGSConnectionX11.m itself: the selection of the
# events, the two branches of -processXEvent: that handle them and the two methods they call are cut out of the
# source and compiled into the test as C, with the release of the cached layout and the reset of the composition
# replaced by the test's own functions. It runs twice on a private Xvfb (never the user's session): with XKB, and as
# a client of a server without it.
set -euo pipefail
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
for tool in cc Xvfb setxkbmap; do
    command -v "$tool" > /dev/null || { echo "SKIP: $tool is not installed"; exit 0; }
done
temp=$(mktemp -d)
server=
cleanup() {
    if [ -n "$server" ]; then kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; fi
    rm -rf "$temp"
}
trap cleanup EXIT
source=$root/CoreGraphics/X11.backend/CGSConnectionX11.m
objc='s/^-(void) \(_[A-Za-z]*\)$/static void \1(void)/; s/\[self \(_[A-Za-z]*\)\];/\1();/
    s/\[_keyboardLayout release\];/dropLayout();/; s/\[_keyboard resetComposition\];/resetComposition();/
    s/_keyboardLayout = nil;//; s/@synchronized (self)//'
grep -E 'keymapEvents =|XkbSelectEvents\(|XkbSelectEventDetails\(' "$source" > "$temp/select.inc"
# The methods and the MappingNotify case may be absent; the XKB branch may not.
awk '/^-\(void\) _keyboard(Layout|Mapping)Changed$/ { on = 1 } on { print } on && /^}/ { on = 0 }' "$source" |
    sed "$objc" > "$temp/methods.inc"
awk '/case MappingNotify:/ { on = 1 } on { print } on && /return YES;/ { exit }' "$source" | sed "$objc" > "$temp/mapping.inc"
awk '/if \(event->type == _xkbEventBase\)/ { on = 1 } /else if \(X11RandRHandleLayoutChange/ { on = 0 } on' "$source" |
    sed "$objc" > "$temp/xkb.inc"
[ -s "$temp/select.inc" ] && [ -s "$temp/xkb.inc" ] || { echo "FAIL: the keymap code was not found in $source"; exit 1; }
cc -Wall -Wno-deprecated-declarations -I"$temp" "$root/tests/x11-keymap-change.c" -lX11 -lXtst -o "$temp/probe"

Xvfb -displayfd 3 -noreset -nolisten tcp -screen 0 640x480x24 3> "$temp/display" > "$temp/xvfb.log" 2>&1 &
server=$!
for _ in $(seq 100); do [ -s "$temp/display" ] && break; sleep 0.1; done
[ -s "$temp/display" ] || { echo "FAIL: Xvfb did not start"; cat "$temp/xvfb.log"; exit 1; }
export DISPLAY=:$(cat "$temp/display")

status=0
"$temp/probe" xkb || status=1
"$temp/probe" core || status=1
[ $status = 0 ] && echo "PASS: x11 keymap change" || echo "FAIL: x11 keymap change"
exit $status
