#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# The KWin counterpart of appkit-window-drag-wayland.sh: the windows of tests/appkit-window-drag.m on a private KWin
# (--no-lockscreen) whose pointer is a libei device (appkit-global-menu/kwin-pointer.c) and whose windows are placed and
# read with KWin scripts. Each window is pressed at a point, dragged by an offset and released; KWin must have moved
# exactly the windows that are meant to move.
#
#   appkit-window-drag-kwin.py GUEST_PROGRAM
#
# DARLING names the darling launcher (default: darling). Needs kwin_wayland, libei and its headers, python3-dbus, gdbus,
# dbus-monitor and a C compiler.
import importlib.util
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "appkit-global-menu"))
spec = importlib.util.spec_from_file_location("kwinbar", os.path.join(HERE, "appkit-global-menu", "run-kwin-bar.py"))
kwinbar = importlib.util.module_from_spec(spec)
spec.loader.exec_module(kwinbar)
from common import check, finish, read, wait_for  # noqa: E402

DX, DY = 80, 60
# name, where the window goes, press point in the window, whether it moves (as in the Wayland wrapper)
CASES = [("perform-drag", 20, 100, 150, 100, True), ("not-movable", 420, 100, 150, 100, False),
         ("titlebar", 820, 100, 150, 10, True), ("below-titlebar", 20, 400, 150, 60, False),
         ("frame-subclass", 420, 400, 150, 40, True), ("background", 820, 400, 150, 100, True)]

PLACE = """
var places = {%s};
var windows = workspace.windowList();
for (var i = 0; i < windows.length; i++) {
    var p = places[windows[i].caption];
    if (p !== undefined) {
        var g = windows[i].frameGeometry;
        windows[i].frameGeometry = {x: p[0], y: p[1], width: g.width, height: g.height};
    }
}
"""


def find(session, name):
    for window in session.windows():
        if window.get("title") == name:
            return window
    return None


def main():
    program = sys.argv[1]
    work = tempfile.mkdtemp(prefix="kwin-drag-", dir=os.environ.get("TMPDIR"))
    session = kwinbar.Session(work, program)
    log = os.path.join(work, "out.txt")
    darling = os.environ.get("DARLING", "darling")
    try:
        env = ["WAYLAND_DISPLAY=" + os.path.join(session.runtime, kwinbar.SOCKET), "DARLING_APPKIT_BACKEND=wayland",
               "XDG_RUNTIME_DIR=" + session.runtime]
        process = subprocess.Popen(["timeout", "-s", "KILL", "150", darling, "shell", "env"] + env +
                         ["/Volumes/SystemRoot" + os.path.abspath(program), "40"],
                         stdin=subprocess.DEVNULL, stdout=open(log, "w"), stderr=subprocess.STDOUT)
        check(wait_for(log, "READY", 90), "the program is ready")
        time.sleep(2)
        # A client cannot place its windows: spread them out so that none covers another.
        script = os.path.join(work, "place.js")
        with open(script, "w") as f:
            f.write(PLACE % ", ".join('"%s": [%d, %d]' % (n, x, y) for n, x, y, _, _, _ in CASES))
        reply = session.gdbus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.loadScript", script, "darling-place")
        number = "".join(c for c in reply.split(",")[0] if c.isdigit())
        session.gdbus("org.kde.KWin", "/Scripting/Script" + number, "org.kde.kwin.Script.run")
        time.sleep(1)
        for name, _, _, px, py, moves in CASES:
            window = find(session, name)
            check(window is not None, "%s: KWin has the window" % name)
            if window is None:
                continue
            x0, y0 = window["x"], window["y"]
            x, y = window["cx"] + px, window["cy"] + py
            session.point("move %d %d" % (x, y))
            session.point("down")
            for i in range(1, 9):
                session.point("move %d %d" % (x + DX * i // 8, y + DY * i // 8))
            session.point("up")
            time.sleep(1)
            after = find(session, name)
            if after is None:
                check(False, "%s: the window went away" % name)
                continue
            mx, my = after["x"] - x0, after["y"] - y0
            wx, wy = (DX, DY) if moves else (0, 0)
            check(abs(mx - wx) <= 1 and abs(my - wy) <= 1, "%s: moved %d,%d; expected %d,%d" % (name, mx, my, wx, wy))
        kwinbar.stop(process)
    finally:
        session.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
