#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# A nonactivating panel that cannot become the key window, and answers -isKeyWindow itself. It gets the keyboard when it
# appears and when it is clicked, also if it says that it is key only after the press or gets a new surface right then. It does
# not take the keyboard when it is only ordered while the user types elsewhere. Sway gives a panel the keyboard by a click only,
# and takes it away whenever a panel of the program gets a new surface, so nothing is ordered after a click there.
#
#   panel-says-key.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is appkit.m built for the guest; see appkit.py for what else is needed.
import sys
import time

from desktop import HEIGHT, check, finish, start_desktop, start_inactive, wait_until

KEY_A, KEYS = 30, 20


def main():
    desktop = start_desktop()
    at_once = desktop.gives_keyboard_at_once
    try:
        other, program = start_inactive(desktop, sys.argv[1])

        def keys_go(panel, what, reorder=False):
            before = [len(p.lines("KEY")) for p in (other, program)]
            ordered = len(program.lines("REORDERED"))
            if reorder:
                program.tell("reorder 60 ff0000 0000ff", 0)
            for _ in range(KEYS):
                desktop.key(KEY_A, wait=0.03)
            if reorder:
                wait_until(lambda: len(program.lines("REORDERED")) > ordered)
            time.sleep(0.4)
            got = [len(p.lines("KEY")) - n for p, n in zip((other, program), before)]
            check(got == ([0, KEYS] if panel else [KEYS, 0]),
                  "%s: the keys go to the %s (%d there, %d in the panel)" % (what, "panel" if panel else "other window", *got))

        def click_panel():
            desktop.point(250, 400)
            desktop.click(420, HEIGHT - 320)
            time.sleep(0.5)

        def click_other():
            desktop.click(250, 400)
            time.sleep(0.5)

        program.tell("new ff0000 panel 104 400 300 320 90 sayskey;new 0000ff panel 104 450 320 100 50")
        program.tell("alpha ff0000 0;show ff0000;show 0000ff", 0.2)
        program.tell("alpha ff0000 1;show 0000ff", 0.02)
        program.tell("show ff0000", 0)
        program.tell("show 0000ff", 1)
        keys_go(at_once, "it fades in and is ordered meanwhile")
        click_other()
        keys_go(False, "the other window is clicked, the panel is ordered", True)
        if at_once:
            program.tell("onpress 3 show ff0000,show 0000ff")
        click_panel()
        keys_go(True, "it is clicked" + (", and ordered 3 ms later" if at_once else ""))
        click_panel()
        keys_go(True, "it is clicked again")
        click_other()
        keys_go(False, "the other window is clicked again, the panel is ordered", True)
        if at_once:
            for milliseconds, commands in ((3, "sayskey ff0000 1,show ff0000,show 0000ff"), (0, "sayskey ff0000 1")):
                program.tell("sayskey ff0000 0;onpress %d %s" % (milliseconds, commands))
                click_panel()
                keys_go(True, "it says so only %d ms after the press (%s)" % (milliseconds, commands))
                click_other()
        program.tell("onpress 0 state")
        program.tell("alpha ff0000 0", 2.5)
        keys_go(False, "it is transparent")
        program.tell("alpha ff0000 1", 1)
        keys_go(at_once, "it appears again")

        # Another panel of the program has the keyboard.
        program.tell("new 00ffff panel 104 800 300 100 100 key;show 00ffff", 0.5)
        desktop.click(850, HEIGHT - 350)
        time.sleep(0.5)
        before = program.lines("KEY").count("KEY 00ffff")
        keys_go(True, "a second panel is clicked", at_once)
        got = program.lines("KEY").count("KEY 00ffff") - before
        check(got == KEYS, "they go to the second panel%s (%d of %d)" % (" while the first is ordered" if at_once else "", got, KEYS))
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
