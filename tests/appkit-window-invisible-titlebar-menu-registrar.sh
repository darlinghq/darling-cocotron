#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Runs tests/appkit-window-invisible-titlebar-menu.m with a global menu registrar on a private session bus: the
# desktop shows the menu, so the program must see no menu bar window and no strips. Usage:
#   appkit-window-invisible-titlebar-menu-registrar.sh x11|wayland <command that runs the guest binary, such as
#   "darling shell env DBUS_SESSION_BUS_ADDRESS=@BUS@ DISPLAY=:99 /path/appkit-window-invisible-titlebar-menu">
# The word @BUS@ in the command is replaced by the address of the private bus; the backend name and the word
# registrar are appended to the command. Needs dbus-daemon, a C compiler and the dbus-1 development files.
set -u
backend=$1; shift
work=$(mktemp -d)
here=$(dirname "$(readlink -f "$0")")
cc -o "$work/fake-registrar" "$here/appkit-global-menu/fake-registrar.c" $(pkg-config --cflags --libs dbus-1) || exit 2
dbus-daemon --session --address="unix:path=$work/bus" --nofork > /dev/null 2>&1 &
bus=$!
trap 'kill $bus $registrar 2>/dev/null; rm -rf "$work"' EXIT
for _ in $(seq 50); do [ -S "$work/bus" ] && break; sleep 0.1; done
DBUS_SESSION_BUS_ADDRESS="unix:path=$work/bus" "$work/fake-registrar" "$work/registrar.log" 300 > /dev/null 2>&1 &
registrar=$!
sleep 1
args=()
for word in "$@"; do args+=("${word//@BUS@/unix:path=$work/bus}"); done
"${args[@]}" "$backend" registrar < /dev/null
