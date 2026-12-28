#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# A CoreGraphics toplevel window of the kind kCGSToplevelKindPlaced is on the screen exactly at its frame, on both outputs,
# when it is shown, moved, resized, hidden and shown again.
#
#   coregraphics.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is coregraphics.m built for the guest. DARLING names the darling launcher (default: darling). Needs the
# compositor; with KWin kscreen-doctor, with sway grim.
import sys

from desktop import Program, check, expect_place, finish, start_desktop


def main():
    desktop = start_desktop()
    try:
        program = Program(desktop, sys.argv[1])
        x, y, width, height = desktop.second

        def expect(frame, what):
            expect_place(desktop, ("ff0000",) + tuple(frame[2:]), frame, what)

        def tell(command, frame, what):
            program.tell("%s ff0000 %d %d %d %d" % ((command,) + frame))
            expect(frame, what)
        tell("show", (300, 200, 320, 90), "shown at its frame")
        tell("frame", (500, 400, 320, 90), "moved")
        tell("frame", (500, 400, 400, 130), "resized")
        tell("frame", (100, 60, 210, 80), "moved and resized")
        tell("frame", (0, 0, 1280, 720), "over the whole output")
        frame = (x + 120, 300, 320, 90)
        tell("move-to-output", frame, "on the second output")
        program.tell("hide ff0000")
        check(desktop.place("ff0000", 320, 90) is None, "hidden")
        tell("show", (40, 610, 320, 90), "shown again on the first one")
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
