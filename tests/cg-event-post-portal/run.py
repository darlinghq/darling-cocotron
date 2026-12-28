#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Runs ../cg-event-post-portal.m against a stand-in for the desktop's RemoteDesktop portal (portal.c), on a session bus
# and in a headless sway of its own. The session of the desktop is not touched. Usage:
#
#   run.py [-m MODE] GUEST-BINARY [RUNNER...]
#
# RUNNER starts a program in Darling, `darling shell` by default. The mode "silent" takes two minutes and only runs
# when it is named. Needs sway, dbus-daemon, wayland-scanner, and a C compiler with the headers of dbus-1,
# wayland-client and xkbcommon. TMPDIR must be a short path.
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

# Stopping the test stops its bus and its compositor too.
signal.signal(signal.SIGTERM, lambda *_: sys.exit(143))

arguments = sys.argv[1:]
only = None
if arguments[0] == "-m":
    only = arguments[1]
    arguments = arguments[2:]
binary = os.path.abspath(arguments[0])
runner = arguments[1:] or ["darling", "shell"]
here = os.path.dirname(os.path.abspath(__file__))
work = tempfile.mkdtemp(prefix="portal.")
failures = 0

flags = subprocess.run(["pkg-config", "--cflags", "--libs", "dbus-1", "wayland-client", "xkbcommon"],
                       stdout=subprocess.PIPE, text=True, check=True).stdout.split()
protocol = os.path.join(here, "..", "wayland-virtual-keyboard.xml")
for kind, name in (("client-header", "virtual-keyboard-client.h"), ("private-code", "virtual-keyboard.c")):
    subprocess.run(["wayland-scanner", kind, protocol, os.path.join(work, name)], check=True)
portal = os.path.join(work, "portal")
subprocess.run(["cc", "-I", work, "-o", portal, os.path.join(here, "portal.c"),
                os.path.join(work, "virtual-keyboard.c")] + flags, check=True)


def wait(condition):
    end = time.time() + 15
    while time.time() < end:
        found = condition()
        if found:
            return found
        time.sleep(0.05)
    return None


def text(path):
    return open(path).read() if os.path.exists(path) else ""


def run(mode, program, seconds):
    """The output of the program and what the portal (None: there is none) was asked."""
    # Short, and without the characters that a bus address would need escaped.
    directory = tempfile.mkdtemp(dir=work)
    config = os.path.join(directory, "sway.conf")
    with open(config, "w") as f:
        f.write("output * resolution 1280x720\ndefault_floating_border none\nfor_window [shell=\".*\"] floating enable\n")
    environment = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_DISPLAY", "SWAYSOCK", "I3SOCK")}
    address = "unix:path=" + os.path.join(directory, "bus")
    environment.update(XDG_RUNTIME_DIR=directory, DBUS_SESSION_BUS_ADDRESS=address, WLR_BACKENDS="headless",
                       WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1")
    started = []
    log = os.path.join(directory, "portal.log")
    try:
        started.append(subprocess.Popen(["dbus-daemon", "--session", "--nofork", "--nopidfile", "--address=" + address],
                                        env=environment, stderr=subprocess.DEVNULL))
        started.append(subprocess.Popen(["sway", "-c", config], env=environment, stdout=subprocess.DEVNULL,
                                        stderr=open(os.path.join(directory, "sway.log"), "w")))
        socket = wait(lambda: [f for f in os.listdir(directory) if f.startswith("wayland-") and not f.endswith(".lock")])
        if not socket or not wait(lambda: os.path.exists(os.path.join(directory, "bus"))):
            sys.exit("FAIL: no compositor or no session bus, see " + directory)
        environment["WAYLAND_DISPLAY"] = os.path.join(directory, socket[0])
        if mode is not None:
            started.append(subprocess.Popen([portal, log, mode], env=environment))
            if not wait(lambda: "READY" in text(log)):
                sys.exit("FAIL: the portal did not start")
        guest = runner + ["env", "DBUS_SESSION_BUS_ADDRESS=" + address, "DARLING_APPKIT_BACKEND=wayland",
                          "WAYLAND_DISPLAY=" + environment["WAYLAND_DISPLAY"], "XDG_RUNTIME_DIR=" + directory,
                          "/Volumes/SystemRoot" + binary] + program
        output = subprocess.run(guest, env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, timeout=seconds + 60).stdout.decode(errors="replace")
    finally:
        for process in reversed(started):
            process.terminate()
            process.wait()
    return output, text(log).split("\n")[1:-1]


def case(name, mode, program, expected):
    """`expected` checks the calls the portal got."""
    global failures
    if only not in (None, name) or (only is None and name == "silent"):
        return
    output, calls = run(mode, program, 170 if name == "silent" else 60)
    ok = "PASSED " + program[0] in output and "FAIL" not in output and expected(calls)
    failures += not ok
    print("%s: %s" % ("PASS" if ok else "FAIL", name))
    if not ok or only:
        print("".join("    " + line + "\n" for line in output.splitlines() + ["portal: " + ", ".join(calls)]), end="")
    sys.stdout.flush()


asked = ["Get", "CreateSession", "SelectDevices", "OPTION types 1", "Start"]


def keys(calls):
    return [tuple(map(int, call.split()[1:])) for call in calls if call.startswith("KEY")]


a, s, shift, command = 30, 31, 42, 125
other = [(a, 1), (a, 0), (shift, 1), (a, 1), (shift, 0), (shift, 1), (a, 0), (shift, 0),
         (command, 1), (s, 1), (s, 0), (command, 0), (shift, 1), (shift, 0)]

case("preflight", "allow", ["preflight", "1"], lambda calls: calls == ["Get"])
case("no portal", None, ["preflight", "0"], lambda calls: True)
case("no keyboard to be had", "pointer", ["preflight", "0"], lambda calls: calls == ["Get"])
case("other programs", "allow", ["other"], lambda calls: calls[:5] == asked and keys(calls) == other)
# The keys went out and came back: the program got them from the compositor.
case("own window", "allow", ["own"], lambda calls: calls[:5] == asked and len(keys(calls)) == 14)
case("a key refused", "picky", ["picky"], lambda calls: len(keys(calls)) == 4)
case("read late", "allow", ["late"], lambda calls: len(keys(calls)) == 60)
case("refused", "deny", ["ended"], lambda calls: calls == asked)
case("keyboard not given", "nokeys", ["ended"], lambda calls: calls == asked)
case("session closed", "closes", ["ended"], lambda calls: calls == asked + ["KEY 30 1"])
case("portal gone", "leaves", ["ended"], lambda calls: calls == asked + ["KEY 30 1"])
case("silent", "silent", ["silent"], lambda calls: calls == asked)

if failures:
    print("FAILED %d, see %s" % (failures, work))
else:
    shutil.rmtree(work)
    print("ALL PASSED")
sys.exit(1 if failures else 0)
