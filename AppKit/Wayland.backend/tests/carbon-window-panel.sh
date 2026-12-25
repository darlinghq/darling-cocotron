#!/bin/sh
# Runs carbon-window-panel.m (built for the guest) in an installed Darling against
# a private headless sway and checks that the panel floats over the Carbon window.
#   carbon-window-panel.sh <guest path of the built program>
# Needs sway, swaymsg and python3. Sway gets its own runtime directory; nothing
# of the running desktop session is used or touched.
set -eu
program=${1:?usage: carbon-window-panel.sh <guest path of the built program>}
work=$(mktemp -d)
sway_pid=
cleanup() {
    [ -z "$sway_pid" ] || kill "$sway_pid" 2>/dev/null || true
    wait 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT INT TERM
printf 'output HEADLESS-1 mode 1280x720\n' > "$work/sway.conf"
unset DISPLAY WAYLAND_DISPLAY SWAYSOCK I3SOCK
export XDG_RUNTIME_DIR="$work"
env WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -c "$work/sway.conf" > "$work/sway.log" 2>&1 &
sway_pid=$!
i=0
while ! ls "$work"/sway-ipc.*.sock >/dev/null 2>&1 || ! ls "$work"/wayland-* >/dev/null 2>&1; do
    i=$((i + 1)); [ $i -gt 100 ] && { cat "$work/sway.log"; echo "sway did not start" >&2; exit 2; }
    sleep 0.1
done
export SWAYSOCK="$(ls "$work"/sway-ipc.*.sock)"
export WAYLAND_DISPLAY="$(basename "$(ls "$work"/wayland-* | grep -v lock | head -n 1)")"
darling shell env WAYLAND_DISPLAY="$WAYLAND_DISPLAY" XDG_RUNTIME_DIR="$work" "$program" > "$work/program.log" 2>&1 &
i=0
until grep -q READY "$work/program.log"; do
    i=$((i + 1)); [ $i -gt 600 ] && { cat "$work/program.log"; echo "FAIL: the program did not get ready"; exit 1; }
    sleep 0.1
done
sleep 3
swaymsg -t get_tree > "$work/tree.json"
python3 -I - "$work/tree.json" <<'PY'
import json, sys
found = {}
def walk(node):
    if node.get("name") in ("carbon-owner", "modal-panel"):
        found[node["name"]] = node["type"]
    for child in node.get("nodes", []) + node.get("floating_nodes", []):
        walk(child)
walk(json.load(open(sys.argv[1])))
ok = found.get("modal-panel") == "floating_con" and "carbon-owner" in found
print("%s: %s" % ("PASS" if ok else "FAIL", found))
sys.exit(0 if ok else 1)
PY
