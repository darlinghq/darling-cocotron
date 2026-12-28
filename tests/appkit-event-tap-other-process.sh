#!/bin/bash
# Copyright (C) 2026 Darling contributors
#
# Runs appkit-event-tap-other-process and types the keys it asks for into the window system, one after the other.
# Usage: appkit-event-tap-other-process.sh <command that runs the test>
# $TYPE is the command that types one key: "xdotool key" (the default, X11 with a window manager) or "wtype -s 100"
# (Wayland compositors with virtual keyboards).
set -u
"$@" < /dev/null 2>&1 | {
    status=1
    while IFS= read -r line; do
        case $line in
            TYPE\ *) for key in ${line#TYPE }; do ${TYPE:-xdotool key} "$key"; done ;;
            DONE\ 0\ *) status=0; echo "$line" ;;
            *) echo "$line" ;;
        esac
    done
    exit $status
}
