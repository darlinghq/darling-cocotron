#!/usr/bin/env python3
# Copyright (C) 2027 Lubos Dolezel
#
# A menu that an application draws itself, in a borderless panel at the level of pop-up menus, next to something in its
# window. The compositor places the window and does not tell the application where, so the menu has to be placed relative to
# the window and not at the screen position that its frame names. The same panel of an application that is not active has no
# window to belong to and is on the screen at its frame.
#
#   popup-panel.py GUEST_PROGRAM sway
#
# GUEST_PROGRAM is appkit.m built for the guest; see appkit.py for what else is needed.
import glob
import os
import subprocess
import sys

from desktop import Program, check, expect_place, finish, start_desktop, start_inactive, wait_until

WINDOW, MENU = "00ffff", "ff0000"
ACROSS, DOWN = 500, 300  # the content of the window


def main():
    desktop = start_desktop()
    try:
        def sway(command):
            socket = glob.glob(os.path.join(desktop.runtime, "sway-ipc.*.sock"))[0]
            subprocess.run(["swaymsg", "-q", "-s", socket, command], env=desktop.env, check=True)

        sway("for_window [title=\"%s\"] floating enable" % WINDOW)
        program = Program(desktop, sys.argv[1])
        program.tell("new %s titled 0 100 100 %d %d" % (WINDOW, ACROSS, DOWN))
        program.tell("key " + WINDOW, 1.5)

        def expect_menu(what, left, bottom, width, height):
            """A menu that is `left` and `bottom` away from the lower left corner of the content of the window."""
            program.tell("state")
            state = program.lines("STATE")[-1].split()
            frame = [float(n) for n in state[state.index(WINDOW, 5) + 1:][:2]]
            program.tell("frame %s %g %g %d %d" % (MENU, frame[0] + left, frame[1] + bottom, width, height))
            x, y = desktop.place(WINDOW, ACROSS, DOWN)
            want = (x + left, y + DOWN - bottom - height)
            program.tell("show " + MENU)
            wait_until(lambda: desktop.place(MENU, width, height) == want, 3)
            check(desktop.place(MENU, width, height) == want, "%s (%s, expected %s)" %
                  (what, desktop.place(MENU, width, height), want))
            program.tell("hide " + MENU)
            check(desktop.place(MENU, width, height) is None, "it is hidden")

        program.tell("new %s panel 101 0 0 80 60" % MENU)
        for x, y in ((300, 200), (620, 90)):
            sway("[title=\"%s\"] move absolute position %d %d" % (WINDOW, x, y))
            expect_menu("a menu in a window that is at %d, %d" % (x, y), 120, 100, 80, 60)
        expect_menu("a menu of another size elsewhere in the window", 300, 40, 100, 90)
        program.stop()

        inactive = start_inactive(desktop, sys.argv[1])[1]
        inactive.tell("new %s panel 101 400 300 80 60" % MENU)
        inactive.tell("show " + MENU)
        expect_place(desktop, (MENU, 80, 60), (400, 300, 80, 60), "the panel of an application that is not active")
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
