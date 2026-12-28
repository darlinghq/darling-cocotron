#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# Floating panels and overlays of an application that is not active, over the window of another application that has the
# keyboard: they are on the screen where their frames are, above that window, in the order of their levels, and leave it the
# keyboard and, where they ignore it, the mouse, also when their program hangs. See -[NSWindow _floatsAboveApplications].
#
#   appkit.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is appkit.m built for the guest. DARLING names the darling launcher (default: darling). Needs what
# coregraphics.py needs, and for the input a C compiler, wayland-scanner and the headers of wayland-client; with KWin the
# protocol file fake-input.xml of KWin's sources in $KWIN_FAKE_INPUT_XML, with sway the headers of xkbcommon.
import signal
import sys

from desktop import HEIGHT, WIDTH, check, expect_place, finish, start_desktop, start_inactive, wait_until

KEY_A = 30


def main():
    desktop = start_desktop()
    try:
        x, y, width, height = desktop.second
        other, program = start_inactive(desktop, sys.argv[1])

        def reaches_other(what):
            """The other application has the keyboard."""
            before = len(other.lines("KEY"))
            desktop.key(KEY_A)
            check(wait_until(lambda: len(other.lines("KEY")) > before, 2), what)

        def click_reaches(target, px, py, what):
            before = len(target.lines("MOUSE"))
            desktop.click(px, py)
            check(wait_until(lambda: len(target.lines("MOUSE")) > before, 2), what)
        reaches_other("the other application has the keyboard")

        # A floating panel.
        panel = ("ff0000", 320, 90)
        program.tell("new ff0000 panel 3 400 300 320 90")
        program.tell("show ff0000")
        expect_place(desktop, panel, (400, 300, 320, 90), "a floating panel of an application that is not active is shown")
        reaches_other("it leaves the keyboard to the other application")
        click_reaches(program, 420, HEIGHT - 320, "it gets a click")
        click_reaches(other, 250, 400, "the other window gets a click beside it")
        check(desktop.place(*panel) == (400, HEIGHT - 390), "the panel is still above it")
        program.tell("frame ff0000 500 200 400 120")
        panel = ("ff0000", 400, 120)
        expect_place(desktop, panel, (500, 200, 400, 120), "moved and resized")
        program.tell("frame ff0000 %d 200 400 120" % (x + 50))
        expect_place(desktop, panel, (x + 50, 200, 400, 120), "moved to the second output")
        program.tell("state")
        scale = program.lines("STATE")[-1].split()[-1]
        check(scale == ("1" if desktop.gives_keyboard_at_once else "2"), "it has the scale of that output (%s)" % scale)
        program.tell("hide ff0000")
        check(desktop.place(*panel) is None, "hidden")
        program.tell("frame ff0000 500 200 400 120")
        program.tell("show ff0000")
        expect_place(desktop, panel, (500, 200, 400, 120), "shown again on the first output")

        # The user drags it.
        program.tell("new ffff00 panel 3 300 300 200 100 drag")
        program.tell("show ffff00")
        desktop.drag([(320 + 4 * i, HEIGHT - 380 + i) for i in range(101)])
        expect_place(desktop, ("ffff00", 200, 100), (700, 200, 200, 100), "a panel dragged by 400, 100")
        program.tell("state")
        check(" ffff00 700 200 200 100 " in program.lines("STATE")[-1], "its frame is the same")
        desktop.drag([(720 + 7 * i, HEIGHT - 280) for i in range(101)])
        expect_place(desktop, ("ffff00", 200, 100), (1400, 200, 200, 100), "a panel dragged to the second output")
        click_reaches(other, 250, 400, "a click after that")
        program.tell("state")
        check(" ffff00 1400 200 200 100 " in program.lines("STATE")[-1], "its frame is the same")
        program.tell("hide ffff00")

        # A backdrop.
        backdrop = ("0000ff", 600, 300)
        program.tell("new 0000ff window 25 400 100 600 300 through")
        program.tell("level ff0000 25")
        program.tell("show 0000ff")
        check(desktop.place(*backdrop) is not None and not desktop.is_above(panel, backdrop), "a window shown last is in front")
        program.tell("below 0000ff ff0000")
        check(desktop.is_above(panel, backdrop), "ordered below the panel")
        program.tell("show 0000ff")
        program.tell("level ff0000 26")
        check(desktop.is_above(panel, backdrop), "the panel has the higher level")
        program.tell("show 0000ff")
        check(desktop.is_above(panel, backdrop), "it stays in front of a lower level that is ordered to the front")
        expect_place(desktop, backdrop, (400, 100, 600, 300), "the backdrop")
        click_reaches(other, 420, HEIGHT - 120, "a click goes through the backdrop")
        program.tell("hide 0000ff")

        # Ordered out, and something else in the same pass of the run loop. The panel has level 26, the backdrop 25.
        def shown(window):
            return desktop.place(*window) is not None
        program.tell("hide ff0000;show 0000ff")
        check(not shown(panel) and shown(backdrop), "a panel is hidden, then a lower window is shown")
        program.tell("hide 0000ff;show ff0000")
        check(shown(panel) and not shown(backdrop), "a window is hidden, then a higher panel is shown")
        program.tell("show 0000ff;hide ff0000")
        check(not shown(panel) and shown(backdrop), "a lower window is shown, then the panel is hidden")
        program.tell("level ff0000 24;frame ff0000 500 420 400 120;show ff0000")  # beside the backdrop
        program.tell("hide ff0000;level ff0000 26")
        check(not shown(panel), "hidden, then given a higher level")
        program.tell("show ff0000")
        program.tell("hide ff0000;behavior ff0000 1")
        check(not shown(panel), "hidden, then allowed on all spaces")
        program.tell("behavior ff0000 0;frame ff0000 500 200 400 120;show ff0000;hide 0000ff")
        program.tell("hide ff0000;show 0000ff;show ff0000")
        check(shown(backdrop) and desktop.is_above(panel, backdrop), "hidden and shown again after a lower window was shown")
        program.tell("level ff0000 25")
        program.tell("hide ff0000;below ff0000 0000ff")
        check(shown(backdrop) and desktop.is_above(backdrop, panel), "hidden and shown again below a window")
        program.tell("hide ff0000;show ff0000")
        check(desktop.is_above(panel, backdrop), "hidden and shown again in front")
        program.tell("level 0000ff 1000")
        program.tell("hide ff0000;behavior ff0000 1;show ff0000")
        check(desktop.is_above(panel, backdrop), "hidden, allowed on all spaces and shown again")
        program.tell("hide ff0000;hide 0000ff")

        # An overlay over the whole output, of a program that hangs at any moment while it is being shown.
        overlay = ("ff00ff", WIDTH, HEIGHT)
        program.tell("new ff00ff window 1000 0 0 %d %d through spaces" % (WIDTH, HEIGHT))
        program.tell("show ff00ff")
        expect_place(desktop, overlay, (0, 0, WIDTH, HEIGHT), "an overlay")
        reaches_other("it leaves the keyboard to the other application")
        for delay in (0, 5, 15, 30, 60, 200):
            program.tell("hide ff00ff")
            program.tell("show ff00ff", 0)
            program.tell("stop %d" % delay, 1)
            click_reaches(other, 250, 400, "a click goes through the overlay of a program stopped after %d ms" % delay)
            if delay == 200:
                check(desktop.place(*overlay) == (0, 0), "that overlay is on the screen")
            program.signal(signal.SIGCONT)
        program.tell("frame ff00ff %d %d %d %d" % (x, HEIGHT - height, width, height))
        expect_place(desktop, ("ff00ff", width, height), (x, HEIGHT - height, width, height), "over the second output")
        program.tell("state")
        check(" ff00ff %d %d %d %d " % (x, HEIGHT - height, width, height) in program.lines("STATE")[-1], "its frame is the same")
        program.process.stdin.write("crash\n")
        program.process.stdin.flush()
        check(wait_until(lambda: desktop.place("ff00ff", width, height) is None, 10), "gone with its program")
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
