#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# A nonactivating panel that has the keyboard comes to the front of the other panels of its application, and keeps the
# keyboard: the window of another application does not get it in between. Under sway, which cannot raise a surface, only the
# order of the panels is checked.
#
#   panel-raise.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is appkit.m built for the guest; see appkit.py for what else is needed.
import re
import sys
import time

from desktop import HEIGHT, check, finish, read, start_desktop, start_inactive

KEY_A = 30
RED, BLUE = ("ff0000", 320, 90), ("0000ff", 100, 50)  # blue is inside red


def main():
    desktop = start_desktop()
    keeps = desktop.gives_keyboard_at_once
    try:
        other, program = start_inactive(desktop, sys.argv[1])
        program.tell("new ff0000 panel 25 400 300 320 90 key front;new 0000ff panel 25 450 320 100 50")

        def click_panel():
            # The pointer comes from outside: under sway, a click on a surface that was made anew below the pointer is lost.
            desktop.point(250, 400)
            desktop.click(420, HEIGHT - 320)
            time.sleep(0.5)

        def click_other():
            desktop.click(250, 400)
            time.sleep(0.5)

        def step(what, blue_above, act):
            enters = lambda: len(re.findall(r"wl_keyboard[#@]\d+\.enter", read(other.log)))
            before, keys = enters(), len(program.lines("KEY"))
            act()
            time.sleep(0.5)
            check(desktop.is_above(BLUE, RED) == blue_above, "%s: the other panel is %s" % (what, "in front" if blue_above else "behind"))
            if keeps:
                desktop.key(KEY_A)
                times = enters() - before
                check(times == 0 and len(program.lines("KEY")) == keys + 1,
                      "%s: the panel keeps the keyboard (the other application got it %d times)" % (what, times))

        def tell(line):
            return lambda: program.tell(line)

        program.tell("show ff0000")
        program.tell("show 0000ff", 1)
        click_other()
        step("the first click on a panel, which orders it to the front", False, click_panel)
        step("the other panel is ordered to the front", True, tell("show 0000ff"))
        step("a click on the panel that has the keyboard", False, click_panel)
        step("the other panel gets a higher level", True, tell("level 0000ff 26"))
        step("the panel is ordered to the front of its level", True, tell("show ff0000"))
        step("the panel gets a higher level still", False, tell("level ff0000 27"))
        step("the other panel is ordered to the front of its level", False, tell("show 0000ff"))
        step("the panel gets the lower level again", True, tell("level ff0000 25"))
        step("ordered out and in within one pass", False, tell("level 0000ff 25;hide ff0000;show ff0000"))
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
