#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# The user has given the keyboard to the window of another application. An application with nonactivating panels then orders
# them, or shows them again, and does not take the keyboard back: every key arrives in the other window.
#
#   keyboard-stays.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is appkit.m built for the guest; see appkit.py for what else is needed.
import sys
import time

from desktop import HEIGHT, check, finish, start_desktop, start_inactive, wait_until

KEY_A, KEYS = 30, 40


def main():
    desktop = start_desktop()
    try:
        other, program = start_inactive(desktop, sys.argv[1])
        program.tell("new ff0000 panel 25 400 300 320 90 key;new 0000ff panel 25 450 320 100 50")

        def click_panel():
            desktop.click(420, HEIGHT - 320)
            time.sleep(0.5)

        def click_other():
            desktop.click(250, 400)
            time.sleep(0.5)

        def keys_stay(what):
            before = [len(p.lines("KEY")) for p in (other, program)]
            ordered = len(program.lines("REORDERED"))
            program.tell("reorder 100 ff0000 0000ff", 0)
            for _ in range(KEYS):
                desktop.key(KEY_A, wait=0.03)
            wait_until(lambda: len(program.lines("REORDERED")) > ordered)
            time.sleep(0.5)
            got = [len(p.lines("KEY")) - n for p, n in zip((other, program), before)]
            check(got == [KEYS, 0], "%s: %d of %d keys arrive in the other window, %d in the panel" % (what, got[0], KEYS, got[1]))

        def show_again():
            program.tell("hide ff0000;hide 0000ff;alpha ff0000 1")
            program.tell("show ff0000;show 0000ff", 1)

        program.tell("show ff0000;show 0000ff", 1)
        click_panel()
        click_other()
        keys_stay("the panel had the keyboard")

        program.tell("hide ff0000;alpha ff0000 0")
        program.tell("key ff0000", 1)
        click_other()
        time.sleep(1.5)
        program.tell("alpha ff0000 1", 1)
        keys_stay("the panel was made key while it was transparent, and is shown now")

        # The application orders its windows before it has read that the keyboard is gone.
        for commands in ("show ff0000", "show 0000ff;show ff0000", "level ff0000 26;level ff0000 25",
                         "behavior ff0000 1;behavior ff0000 0"):
            click_other()
            show_again()
            click_panel()
            program.process.stdin.write("stall 1500;%s\n" % commands)
            program.process.stdin.flush()
            program.done += 1
            time.sleep(0.3)
            click_other()
            wait_until(lambda: len(program.lines("DONE")) >= program.done)
            time.sleep(0.5)
            keys_stay("the application was busy when the user clicked, then: " + commands)
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
