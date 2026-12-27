#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# -[NSScreen visibleFrame] leaves out what the desktop's panels reserve, from the first time it is asked, and follows the
# panels; the menu bars of Darling's applications are not taken for panels. In a private compositor without a real screen, with
# wayland-desktop-panel.c for the panels.
#
#   appkit-screen-visible-frame-panels.py GUEST_PROGRAM [kwin|sway|labwc|x11]
#
# GUEST_PROGRAM is appkit-screen-visible-frame-panels.m built for the guest. DARLING names the darling launcher (default:
# darling). Needs the compositor (default: KWin), wayland-scanner, the headers of wayland-client and xkbcommon and a C compiler.
# With x11: Xvfb, xfwm4, a D-Bus session and the headers of Xlib instead, with x11-desktop-panel.c for the panels.
import os
import re
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "appkit-global-menu"))
from common import check, finish, read, require_no_lockscreen, start_virtual_input  # noqa: E402

LAYER_SHELL = os.path.join(HERE, "..", "CoreGraphics", "WaylandSupport", "protocols", "wlr-layer-shell-unstable-v1.xml")
WIDTH, HEIGHT = 1280, 720  # what a headless output of wlroots has by default
BAR = 22  # a menu bar, and the panel at the top as well, so that the two differ in nothing


def build_panel(work):
    header, code, popup = (os.path.join(work, name) for name in ("layer-shell.h", "layer-shell.c", "popup.c"))
    subprocess.run(["wayland-scanner", "client-header", LAYER_SHELL, header], check=True)
    subprocess.run(["wayland-scanner", "private-code", LAYER_SHELL, code], check=True)
    # The protocol names the interface of xdg-shell's pop-up, which a panel does not use.
    with open(popup, "w") as f:
        f.write('#include <wayland-util.h>\nconst struct wl_interface xdg_popup_interface = {"xdg_popup", 1, 0, 0, 0, 0};\n')
    exe = os.path.join(work, "panel")
    subprocess.run(["cc", "-I", work, "-o", exe, os.path.join(HERE, "wayland-desktop-panel.c"), code, popup,
                    "-lwayland-client"], check=True)
    return exe


def build_x11_panel(work):
    exe = os.path.join(work, "panel")
    subprocess.run(["cc", "-o", exe, os.path.join(HERE, "x11-desktop-panel.c"), "-lX11"], check=True)
    return exe


class Program:
    """The guest program, and the visible frame of the first screen each time it changed."""
    def __init__(self, env, log, *args):
        self.log = log
        names = ("DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS", "DYLD_FRAMEWORK_PATH")
        self.process = subprocess.Popen(["timeout", "-s", "KILL", "90", os.environ.get("DARLING", "darling"), "shell", "env",
                                         "DARLING_APPKIT_BACKEND=%s" % ("x11" if "DISPLAY" in env else "wayland")] + ["%s=%s" % (n, env[n]) for n in names if n in env] +
                                        ["/Volumes/SystemRoot" + os.path.abspath(sys.argv[1])] + list(args),
                                        env=env, stdin=subprocess.DEVNULL, stdout=open(log, "w"), stderr=subprocess.STDOUT)

    def frames(self):
        return [tuple(int(float(v)) for v in m) for m in
                re.findall(r"^visible \{\{([\d.-]+), ([\d.-]+)\}, \{([\d.-]+), ([\d.-]+)\}\}", read(self.log), re.M)]

    def expect(self, frames, what):
        end = time.time() + (60 if len(frames) == 1 else 5)
        while time.time() < end and len(self.frames()) < len(frames):
            time.sleep(0.1)
        time.sleep(1)  # nothing more is to come
        check(self.frames() == frames, "%s: %s" % (what, self.frames()))


def main():
    global HEIGHT
    work = tempfile.mkdtemp(prefix="kwin-panels-", dir=os.environ.get("TMPDIR"))
    runtime = os.path.join(work, "run")
    os.mkdir(runtime, 0o700)
    env = dict(os.environ, XDG_RUNTIME_DIR=runtime, XDG_CONFIG_HOME=os.path.join(work, "config"),
               XDG_CACHE_HOME=os.path.join(work, "cache"), QT_QPA_PLATFORM="offscreen",
               DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent/bus")  # no services, and so no global menu either
    for name in ("DISPLAY", "WAYLAND_DISPLAY"):
        env.pop(name, None)
    name = sys.argv[2] if len(sys.argv) > 2 else "kwin"
    if name == "x11":
        HEIGHT = 1024  # Xvfb's RandR output is 1280x1024 whatever the screen is
    panel_program = build_x11_panel(work) if name == "x11" else build_panel(work)
    if name == "x11":
        display = ":%d" % next(n for n in range(100, 200) if not os.path.exists("/tmp/.X11-unix/X%d" % n))
        command = ["Xvfb", display, "-screen", "0", "%dx%dx24" % (WIDTH, HEIGHT)]
    elif name == "kwin":
        command = ["kwin_wayland", "--virtual", "--no-lockscreen", "--width", str(WIDTH), "--height", str(HEIGHT)]
    else:
        env.update(WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1")
        command = [name] + (["-c", "/dev/null"] if name == "sway" else [])
    compositor = subprocess.Popen(command, env=env, stdout=open(os.path.join(work, "compositor.out"), "w"),
                                  stderr=subprocess.STDOUT)
    panels = []

    def panel(edge, thickness):
        panels.append(subprocess.Popen([panel_program, edge, str(thickness)], env=env))
        time.sleep(1)
        return panels[-1]

    try:
        sockets = [display] if name == "x11" else []
        while not sockets and compositor.poll() is None:
            time.sleep(0.5)
            sockets = [n for n in os.listdir(runtime) if n.startswith("wayland-") and not n.endswith(".lock")]
        if name == "x11":
            env["DISPLAY"] = display
            time.sleep(2)
            panels.append(subprocess.Popen(["dbus-run-session", "--", "xfwm4"], env=env, stdout=subprocess.DEVNULL,
                                           stderr=subprocess.DEVNULL))
            time.sleep(2)
        else:
            env["WAYLAND_DISPLAY"] = os.path.join(runtime, sockets[0])
        if name == "x11":
            pass
        elif name == "kwin":
            require_no_lockscreen(compositor)
        else:  # without a keyboard no program is given the focus, and so none shows a menu bar
            panels.append(start_virtual_input(work, env, WIDTH, HEIGHT))

        # y points up in a visible frame.
        top = panel("top", BAR)
        program = Program(env, os.path.join(work, "plain.txt"), "30")
        want = [(0, 0, WIDTH, HEIGHT - BAR)]
        program.expect(want, "a panel at the top, the first time the frame is asked for")
        bottom = panel("bottom", 44)
        want.append((0, 44, WIDTH, HEIGHT - BAR - 44))
        program.expect(want, "a panel appears at the bottom")
        top.terminate()
        want.append((0, 44, WIDTH, HEIGHT - 44))
        program.expect(want, "the one at the top goes")
        bottom.terminate()
        want.append((0, 0, WIDTH, HEIGHT))
        program.expect(want, "no panel is left")
        left = panel("left", 60)
        want.append((60, 0, WIDTH - 60, HEIGHT))
        program.expect(want, "a panel appears at the left")
        left.terminate()
        program.process.wait()

        # The menu bar is below the panel, and comes off once, whether it is there already or not.
        panel("top", BAR)
        first = Program(env, os.path.join(work, "first.txt"), "40", "bar")
        want = [(0, 0, WIDTH, HEIGHT - 2 * BAR)]
        first.expect(want, "an application that shows a menu bar")
        second = Program(env, os.path.join(work, "second.txt"), "6", "bar")
        second.expect(want, "a second one, started while the first shows its bar")
        second.process.wait()
        first.expect(want, "the first one, after the bar went to the second one")
        check(first.process.poll() is None and compositor.poll() is None, "program and compositor are still there")
        first.process.kill()
    finally:
        for process in panels + [compositor]:
            process.terminate()
        compositor.wait()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
