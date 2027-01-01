#!/usr/bin/env python3
# Copyright (C) 2026 Lubos Dolezel
#
# Runs the guest program appkit-window-placement in its "owned" mode (windows that belong to another window) on a
# compositor or window manager of its own and asks where the windows are.
#
#   appkit-window-attach.py MODE PROGRAM
#
# MODE: sway (a headless sway: no way for a client to place toplevels) or x11 (the X server in $DISPLAY with a window
# manager, xdotool needed: every window is a window of its own, placed where it was asked to be). PROGRAM is the guest
# program (the host path); DARLING names the launcher.
#
# sway: the windows that lie inside their owner are attached to it (not toplevels of the compositor, and they show in the
# screenshot); the one that reaches past the owner is a toplevel of its own; a window moved past the owner's edge becomes a
# toplevel too.
import os
import re
import subprocess
import sys
import tempfile
import time

failures = 0


def check(ok, what, detail=""):
    global failures
    print(("PASS: " if ok else "FAIL: ") + what + ((" (" + detail + ")") if detail else ""))
    if not ok:
        failures += 1


def wait_for(path, text, seconds):
    end = time.time() + seconds
    while time.time() < end:
        try:
            if text in open(path).read():
                return True
        except FileNotFoundError:
            pass
        time.sleep(0.2)
    return False


def sway_titles(ipc):
    import json
    out = subprocess.run(["swaymsg", "-s", ipc, "-r", "-t", "get_tree"], stdout=subprocess.PIPE, text=True).stdout
    names = []

    def walk(node):
        if node.get("type") in ("con", "floating_con") and node.get("name") and not node.get("nodes") and \
                not node.get("floating_nodes"):
            names.append(node["name"])
        for child in node.get("nodes", []) + node.get("floating_nodes", []):
            walk(child)

    walk(json.loads(out))
    return sorted(names)


def main():
    mode, program = sys.argv[1], sys.argv[2]
    work = tempfile.mkdtemp(prefix="appkit-attach-", dir=os.environ.get("TMPDIR"))
    log = os.path.join(work, "guest.out")
    darling = os.environ.get("DARLING", "darling")
    proc = None
    if mode == "sway":
        runtime = os.path.join(work, "sw")
        os.mkdir(runtime, 0o700)
        config = os.path.join(runtime, "config")
        open(config, "w").write("output * resolution 1280x1024\noutput * bg #FFFFFF solid_color\ndefault_border none\n"
                                "default_floating_border none\nfor_window [shell=\".*\"] floating enable\n")
        env = dict(os.environ, XDG_RUNTIME_DIR=runtime, WLR_BACKENDS="headless", WLR_RENDERER="pixman",
                   WLR_LIBINPUT_NO_DEVICES="1")
        env.pop("DISPLAY", None)
        env.pop("WAYLAND_DISPLAY", None)
        proc = subprocess.Popen(["sway", "-c", config], env=env, stdout=open(os.path.join(work, "sway.out"), "w"),
                                stderr=subprocess.STDOUT)
        end = time.time() + 20
        while time.time() < end:
            socks = [f for f in os.listdir(runtime) if re.match(r"wayland-\d$", f)]
            ipc = [f for f in os.listdir(runtime) if f.startswith("sway-ipc")]
            if socks and ipc:
                break
            time.sleep(0.2)
        guest_env = ["WAYLAND_DISPLAY=" + os.path.join(runtime, socks[0]), "DARLING_APPKIT_BACKEND=wayland"]
        ipc = os.path.join(runtime, ipc[0])
    else:
        guest_env = ["DISPLAY=" + os.environ["DISPLAY"], "DARLING_APPKIT_BACKEND=x11"]
    guest = subprocess.Popen(["timeout", "-s", "KILL", "120", darling, "shell", "env"] + guest_env +
                             ["/Volumes/SystemRoot" + os.path.abspath(program), "owned", "14"], stdin=subprocess.DEVNULL,
                             stdout=open(log, "w"), stderr=subprocess.STDOUT)
    try:
        if not wait_for(log, "SHOWN", 60):
            print(open(log).read())
            check(False, "the program shows its windows")
            return 1
        time.sleep(1.5)
        everything = ["child-above", "child-below", "child-outside", "own-a", "panel"]
        if mode == "sway":
            names = sway_titles(ipc)
            check(names == ["child-outside", "own-a"], "only the owner and the window that reaches past it are toplevels",
                  str(names))
            prefix = os.environ.get("ATTACH_SHOTS")
            if prefix:
                subprocess.run(["grim", prefix + "-attached.png"], env=dict(os.environ, WAYLAND_DISPLAY=guest_env[0].split("=", 1)[1]))
            if not wait_for(log, "CROSSED", 30):
                check(False, "the program moves a window past the owner's edge")
            time.sleep(2)
            names = sway_titles(ipc)
            check(names == ["child-above", "child-outside", "own-a"], "a window moved past the owner's edge is a toplevel",
                  str(names))
        else:
            out = subprocess.run(["xdotool", "search", "--onlyvisible", "--name", "."], stdout=subprocess.PIPE,
                                 text=True).stdout.split()
            names = sorted(subprocess.run(["xdotool", "getwindowname", w], stdout=subprocess.PIPE, text=True).stdout.strip()
                           for w in out)
            check([n for n in everything if n in names] == everything, "every window is a window of its own", str(names))
        check(wait_for(log, "CROSSED", 30), "the program ends its steps")
    finally:
        guest.wait(timeout=60)
        subprocess.run([darling, "shutdown"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=60)
        if proc is not None:
            proc.kill()
            proc.wait()
    print("%d failure(s)" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
