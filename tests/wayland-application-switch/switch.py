#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# An application whose window has the keyboard brings the window of another application to the front, and that window gets the
# keyboard; by each of the calls for it. An application that does not have the keyboard gets no such thing from KWin.
#
#   switch.py GUEST_PROGRAM [KIND [frontmost]]
#
# GUEST_PROGRAM is switch.m built for the guest, KIND the kind of window that asks (window, the default, or panel). With
# "frontmost" the accessibility attribute AXFrontmost is tried too, which needs an AppKit that answers accessibility
# requests. DARLING names the darling launcher (default: darling), KWIN_FAKE_INPUT the built tests/kwin-fake-input.c. Needs KWin and
# kscreen-doctor.
import os
import signal
import subprocess
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "wayland-placed-windows"))
from desktop import HEIGHT, Kwin, Program, check, finish  # noqa: E402

KEY_A, BUTTON_LEFT = 30, 272
SIZE = (300, 300)


class Application(Program):
    def __init__(self, desktop, helper, kind, color, x):
        super().__init__(desktop, sys.argv[1], kind, color, str(x), "60", str(SIZE[0]), str(SIZE[1]))
        self.name, self.helper = color, helper
        self.at = (x + SIZE[0] // 2, HEIGHT - 60 - SIZE[1] // 2)
        time.sleep(1.5)
        self.tell("pid")
        self.pid = self.lines("PID")[-1].split()[1]

    def send(self, *commands):
        for command in commands:
            self.helper.stdin.write(command + "\n")
            self.helper.stdin.flush()
            self.helper.stdout.readline()

    def click(self):
        self.send("abs %d %d" % (self.at[0] - 1, self.at[1] - 1), "rel 1 1")
        time.sleep(0.3)
        self.send("button %d 1" % BUTTON_LEFT, "button %d 0" % BUTTON_LEFT)
        time.sleep(1)


def main():
    desktop = Kwin()
    helper = subprocess.Popen([os.environ["KWIN_FAKE_INPUT"]], env=desktop.env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True)
    helper.stdout.readline()
    try:
        # The program that asks last, so that nothing is over its window.
        target = Application(desktop, helper, "window", "00ff00", 400)
        third = Application(desktop, helper, "window", "0000ff", 750)
        asking = Application(desktop, helper, sys.argv[2] if len(sys.argv) > 2 else "window", "ff0000", 50)
        everyone = {"the asking application": asking, "the other application": target, "a third application": third}

        def keyboard():
            """Whose window gets a key."""
            before = {name: len(one.lines("KEY")) for name, one in everyone.items()}
            asking.send("key %d 1" % KEY_A, "key %d 0" % KEY_A)
            time.sleep(0.5)
            return ", ".join(name for name, one in everyone.items() if len(one.lines("KEY")) > before[name]) or "nobody"

        def expect(name, what):
            got = keyboard()
            check(got == name, "%s: the keyboard is with %s" % (what, got))

        for how in ["running", "cps", "manager", "give"] + sys.argv[3:]:
            asking.click()
            expect("the asking application", "%s, before" % how)
            asking.tell("ask %s %s" % (how, target.pid), 1)
            result = asking.lines("ASKED")[-1].split()[2]
            check(result == ("1" if how == "running" else "0"), "%s returns %s" % (how, result))
            expect("the other application", "%s, asked for the other application" % how)
            for name, one in everyone.items():
                one.tell("state", 0)
                print("      %s: %s" % (name, one.lines("STATE")[-1]))

        asking.click()
        asking.tell("thread %s" % target.pid, 1)
        expect("the other application", "asked on another thread")
        asking.click()
        asking.tell("key running %s" % target.pid)
        keyboard()
        expect("the other application", "asked while a key is handled")

        # A compositor that does not answer is not waited for, and what it answers later is not used.
        asking.click()
        asked = len(asking.lines("ASKED"))
        desktop.compositor.send_signal(signal.SIGSTOP)
        asking.tell("ask running %s" % target.pid, 1)
        desktop.compositor.send_signal(signal.SIGCONT)
        time.sleep(1)
        took = int(asking.lines("ASKED")[asked].split()[3])
        check(took < 1000, "the call returns when the compositor does not answer (after %d ms)" % took)
        expect("the asking application", "the answer was too late")
        asking.tell("ask running %s" % target.pid, 1)
        expect("the other application", "asked again")

        third.click()
        expect("a third application", "clicked")
        asking.tell("ask running %s" % target.pid, 1)
        expect("a third application", "asked by an application that does not have the keyboard")
    finally:
        helper.stdin.close()
        helper.wait(timeout=30)
        desktop.close()
    finish()


main()
