#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# Licensed under the MIT license, the same as the rest of this project.
#
# The application's menu bar under a private virtual KWin with two outputs (Wayland, wlr-layer-shell, no global menu): KWin
# has it on the first output, as wide as the output, while the key window and KWin's active output are the second; when the
# first output is switched off it moves to the one that is left.
#
#   run-kwin-two-outputs.py GUEST_PROGRAM
#
# GUEST_PROGRAM is ../appkit-menu-bar-first-screen.m built for the guest. DARLING names the darling launcher (default:
# darling). Needs kwin_wayland, kscreen-doctor, gdbus, dbus-daemon and dbus-monitor.
import importlib.machinery
import importlib.util
import os
import re
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
loader = importlib.machinery.SourceFileLoader("run_kwin_bar", os.path.join(HERE, "run-kwin-bar.py"))
rkb = importlib.util.module_from_spec(importlib.util.spec_from_loader("run_kwin_bar", loader))
loader.exec_module(rkb)
from common import Bus, check, finish, read, require_no_lockscreen, wait_for  # noqa: E402

WIDTH, HEIGHT = rkb.WIDTH, rkb.HEIGHT


class TwoOutputs(rkb.Session):
    """KWin with two outputs side by side, the second one rotated, so that their widths differ. No pointer."""

    def __init__(self, work):
        self.runtime = os.path.join(work, "run")
        os.mkdir(self.runtime, 0o700)
        self.bus = Bus(work)
        self.env = dict(self.bus.env, XDG_RUNTIME_DIR=self.runtime, KWIN_WAYLAND_NO_PERMISSION_CHECKS="1",
                        XDG_CONFIG_HOME=os.path.join(work, "config"), XDG_CACHE_HOME=os.path.join(work, "cache"),
                        XDG_DATA_HOME=os.path.join(work, "data"), QT_QPA_PLATFORM="offscreen",
                        WAYLAND_DISPLAY=rkb.SOCKET)
        self.env.pop("DISPLAY", None)
        self.kwin = subprocess.Popen(["kwin_wayland", "--virtual", "--no-lockscreen", "--socket", rkb.SOCKET, "--width",
                                      str(WIDTH), "--height", str(HEIGHT), "--output-count", "2", "sleep", "1000"],
                                     env=self.env, stdout=open(os.path.join(work, "kwin.out"), "w"),
                                     stderr=subprocess.STDOUT)
        rkb.wait_until(lambda: os.path.exists(os.path.join(self.runtime, rkb.SOCKET)), 30)
        require_no_lockscreen(self.kwin)
        time.sleep(1)
        # Outputs are named: the numbers kscreen-doctor gives them need not follow their positions.
        self.outputs("output.Virtual-1.position.%d,0" % WIDTH, "output.Virtual-1.rotation.left")
        # KWin shows a layer surface that names no output on its active one: make that the second.
        script = os.path.join(work, "second.js")
        with open(script, "w") as f:
            f.write("workspace.slotSwitchToNextScreen();")
        number = re.search(r"\d+", self.gdbus("org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting.loadScript", script,
                                             "darling-second")).group(0)
        self.gdbus("org.kde.KWin", "/Scripting/Script" + number, "org.kde.kwin.Script.run")

    def outputs(self, *settings):
        subprocess.run(["kscreen-doctor"] + list(settings), env=dict(self.env, QT_QPA_PLATFORM="wayland"),
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30, check=True)
        time.sleep(1)

    def bars(self):
        return [(w["x"], w["y"], w["w"]) for w in self.windows() if w["skipTaskbar"] and 0 < w["h"] < 100]


def main():
    work = tempfile.mkdtemp(prefix="kwin-two-outputs-", dir=os.environ.get("TMPDIR"))
    session = TwoOutputs(work)
    process = None
    try:
        log = os.path.join(work, "guest.log")
        process = subprocess.Popen(
            ["timeout", "-s", "KILL", "90", os.environ.get("DARLING", "darling"), "shell", "env",
             "DBUS_SESSION_BUS_ADDRESS=" + session.bus.address, "DARLING_APPKIT_BACKEND=wayland",
             "WAYLAND_DISPLAY=" + os.path.join(session.runtime, rkb.SOCKET),
             "/Volumes/SystemRoot" + os.path.abspath(sys.argv[1]), "layout"],
            stdin=subprocess.DEVNULL, stdout=open(log, "w"), stderr=subprocess.STDOUT)
        check(wait_for(log, "READY", 60), "the program is ready")
        bars = session.bars()
        check(bars == [(0, 0, WIDTH)], "the bar is along the top of the first output (%s)" % bars)
        session.outputs("output.Virtual-0.disable")
        check(wait_for(log, "CHANGED", 40), "the program saw the outputs change")
        bars = session.bars()
        check(len(bars) == 1 and bars[0][2] == HEIGHT, "the bar is along the top of the output that is left (%s)" % bars)
        process.wait()
        for line in read(log).splitlines():
            if line.startswith(("PASS: ", "FAIL: ")):
                check(line.startswith("PASS"), "program: " + line[6:])
    finally:
        if process is not None:
            rkb.stop(process)
        session.close()
        print("work directory: " + work)
    return finish()


if __name__ == "__main__":
    sys.exit(main())
