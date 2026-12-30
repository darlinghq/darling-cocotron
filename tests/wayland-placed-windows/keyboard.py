#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# A nonactivating panel that its program, which is not the active application, makes the key window: it gets the keys, at
# once under KWin, at the user's first click on it under sway. The application stays inactive, and the user can always take
# the keyboard back with a click on another application's window, also when the program hangs.
#
#   keyboard.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is appkit.m built for the guest; see appkit.py for what else is needed.
import signal
import sys

from desktop import HEIGHT, WIDTH, check, finish, start_desktop, start_inactive, wait_until

KEY_A = 30


def main():
    desktop = start_desktop()
    try:
        other, program = start_inactive(desktop, sys.argv[1])
        program.tell("new ff0000 panel 25 400 300 320 90 key")

        def key_goes_to(target, what):
            before = [len(p.lines("KEY")) for p in (other, program)]
            desktop.key(KEY_A)
            wait_until(lambda: [len(p.lines("KEY")) for p in (other, program)] != before, 2)
            got = [len(p.lines("KEY")) - n for p, n in zip((other, program), before)]
            check(got == ([1, 0] if target is other else [0, 1]), what)

        def click_panel():
            desktop.click(420, HEIGHT - 320)

        def click_other():
            desktop.click(250, 400)

        def state(want, what):
            program.tell("state")
            check(program.lines("STATE")[-1].startswith("STATE " + want), "%s (%s)" % (what, program.lines("STATE")[-1][6:]))
        program.tell("show ff0000")
        key_goes_to(other, "showing the panel leaves the keyboard where it is")
        desktop.point(420, HEIGHT - 320)
        key_goes_to(other, "the pointer over the panel does too")
        click_panel()
        key_goes_to(program, "a click gives it to the panel")
        click_other()

        program.tell("key ff0000")
        if not desktop.gives_keyboard_at_once:
            click_panel()
        key_goes_to(program, "the panel gets the keys as the key window")
        state("active 0 key ff0000", "its application stays inactive")
        click_other()
        key_goes_to(other, "a click gives the keyboard to the other application")
        state("active 0 key none", "the panel is not the key window any more")
        click_panel()
        key_goes_to(program, "a click gives it back to the panel")
        program.tell("hide ff0000")
        key_goes_to(other, "the other application has it when the panel is hidden")

        # The surface that the keyboard is asked for is not made yet, or is made anew.
        for commands, what in (
                (("alpha ff0000 0;key ff0000", "alpha ff0000 1"), "made key while it is transparent, then shown"),
                (("key ff0000;behavior ff0000 1",), "made key, and joins all spaces in the same pass"),
                (("frame ff0000 %d 300 320 90;key ff0000;frame ff0000 400 300 320 90" % (WIDTH + 100),),
                 "made key on the second output, and moved to the first one in the same pass")):
            click_other()
            program.tell("hide ff0000;behavior ff0000 0")
            for command in commands:
                program.tell(command, 1)
            if desktop.gives_keyboard_at_once:
                key_goes_to(program, what)
            click_other()
            click_panel()
            key_goes_to(program, what + ": a click gives it the keyboard")
            click_other()
            program.tell("behavior ff0000 1;behavior ff0000 0", 1)
            key_goes_to(other, "another window clicked, the panel's surface made anew")
        program.tell("key ff0000;hide ff0000")

        program.tell("key ff0000")
        if not desktop.gives_keyboard_at_once:
            click_panel()
        key_goes_to(program, "the panel is made key again")
        program.signal(signal.SIGSTOP)
        click_other()
        key_goes_to(other, "a click takes the keyboard from the panel of a stopped program")
        program.signal(signal.SIGCONT)
        program.tell("state")
        program.tell("key ff0000")
        if not desktop.gives_keyboard_at_once:
            click_panel()
        key_goes_to(program, "the panel is made key once more")
        program.process.stdin.write("crash\n")
        program.process.stdin.flush()
        program.process.wait()
        key_goes_to(other, "the other application has the keyboard when the program is gone")
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
