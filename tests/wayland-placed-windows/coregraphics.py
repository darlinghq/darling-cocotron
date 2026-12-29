#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# A CoreGraphics toplevel window of the kind kCGSToplevelKindPlaced is on the screen exactly at its frame, on both outputs,
# when it is shown, moved, resized, hidden and shown again.
#
#   coregraphics.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is coregraphics.m built for the guest. DARLING names the darling launcher (default: darling). Needs the
# compositor; with KWin kscreen-doctor, with sway grim. With sway and $VIRTUAL_POINTER and $VIRTUAL_KEYBOARD (built
# tests/wayland-virtual-pointer.c and tests/virtual-keyboard-keys.c), also that such a window that takes keyboard input has
# the keyboard after a click in it, and not before; the same with KWin and $KWIN_FAKE_INPUT (built tests/kwin-fake-input.c).
import os
import subprocess
import sys
import time

from desktop import HEIGHT, WIDTH, Program, check, expect_place, finish, start_desktop


def held_while_a_is_down(desktop, program):
    keys = subprocess.Popen([os.environ["VIRTUAL_KEYBOARD"], "300", "w500", "30:1", "w3000", "30:0"], env=desktop.env)
    time.sleep(1.5)
    program.tell("held")
    keys.wait(timeout=30)
    return program.lines("HELD")[-1] == "HELD 1"


def click_and_type(desktop, program):
    pointer = subprocess.Popen([os.environ["VIRTUAL_POINTER"]], env=desktop.env, stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, text=True)
    pointer.stdout.readline()
    program.tell("hide ff0000")
    program.tell("keys ff0000 300 200 320 90")
    check(not held_while_a_is_down(desktop, program), "shown, it does not have the keyboard")
    # The helper's positions are of 1920x1080 for the whole layout, which is two outputs: WIDTH + 800 by HEIGHT.
    at = "%d %d\n" % ((300 + 160) * 1920 // (WIDTH + 800), (HEIGHT - 200 - 45) * 1080 // HEIGHT)
    for command in ("move " + at, at):
        pointer.stdin.write(command)
        pointer.stdin.flush()
        pointer.stdout.readline()
        # The program looks at its events only while it does a command.
        program.tell("held")
    check(held_while_a_is_down(desktop, program), "clicked, it has the keyboard")
    pointer.stdin.close()
    pointer.wait(timeout=30)


def point_click_and_type_in_kwin(desktop, program):
    helper = subprocess.Popen([os.environ["KWIN_FAKE_INPUT"]], env=desktop.env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True)
    helper.stdout.readline()

    def send(*commands):
        for command in commands:
            helper.stdin.write(command + "\n")
            helper.stdin.flush()
            helper.stdout.readline()
        # The program looks at its events only while it does a command.
        program.tell("held")
        return program.lines("HELD")[-1] == "HELD 1"

    program.tell("hide ff0000")
    program.tell("keys ff0000 300 200 320 90")
    send("abs %d %d" % (460, HEIGHT - 245), "rel 1 1")
    check(not send("key 30 1"), "the pointer over it, it does not have the keyboard")
    send("key 30 0")
    send("button 272 1", "button 272 0")
    check(send("key 30 1"), "clicked, it has the keyboard")
    send("key 30 0")
    helper.stdin.close()
    helper.wait(timeout=30)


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
        if len(sys.argv) > 2 and sys.argv[2] == "sway" and "VIRTUAL_POINTER" in os.environ and "VIRTUAL_KEYBOARD" in os.environ:
            click_and_type(desktop, program)
        elif "KWIN_FAKE_INPUT" in os.environ:
            point_click_and_type_in_kwin(desktop, program)
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
