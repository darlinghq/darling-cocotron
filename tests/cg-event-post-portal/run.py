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
# when it is named. Needs sway, dbus-daemon, wayland-scanner, wlr-protocols (or $WLR_PROTOCOLS, a copy of it), and a C
# compiler with the headers of dbus-1, wayland-client and xkbcommon. TMPDIR must be a short path.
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
wlr = os.environ.get("WLR_PROTOCOLS") or subprocess.run(["pkg-config", "--variable=pkgdatadir", "wlr-protocols"],
                                                       stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
for device, protocol in (("keyboard", os.path.join(here, "..", "wayland-virtual-keyboard.xml")),
                         ("pointer", os.path.join(wlr, "unstable", "wlr-virtual-pointer-unstable-v1.xml"))):
    for kind, name in (("client-header", "virtual-%s-client.h"), ("private-code", "virtual-%s.c")):
        subprocess.run(["wayland-scanner", kind, protocol, os.path.join(work, name % device)], check=True)
portal = os.path.join(work, "portal")
subprocess.run(["cc", "-I", work, "-o", portal, os.path.join(here, "portal.c"),
                os.path.join(work, "virtual-keyboard.c"), os.path.join(work, "virtual-pointer.c")] + flags, check=True)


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


ONE = (["resolution 1280x720"], "1280x720", ["1,0,0,1280,720,0"])


def run(mode, program, seconds, desktop):
    """The output of the program and what the portal (None: there is none) was asked."""
    outputs, size, streams = desktop
    # Short, and without the characters that a bus address would need escaped.
    directory = tempfile.mkdtemp(dir=work)
    config = os.path.join(directory, "sway.conf")
    with open(config, "w") as f:
        for number, output in enumerate(outputs, 1):
            f.write("output HEADLESS-%d %s\n" % (number, output))
        # Where the test believes its window to be.
        f.write("default_floating_border none\n"
                "for_window [title=\"^portal$\"] floating enable, move absolute position 100 420\n")
    environment = {k: v for k, v in os.environ.items() if k not in ("DISPLAY", "WAYLAND_DISPLAY", "SWAYSOCK", "I3SOCK")}
    address = "unix:path=" + os.path.join(directory, "bus")
    environment.update(XDG_RUNTIME_DIR=directory, DBUS_SESSION_BUS_ADDRESS=address, WLR_BACKENDS="headless",
                       WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1", WLR_HEADLESS_OUTPUTS=str(len(outputs)))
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
            started.append(subprocess.Popen([portal, log, mode, size] + streams, env=environment))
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
    # AppKit may read the desktop's appearance from the same bus at any time.
    calls = text(log).split("\n")[1:-1]
    return output, [call for call in calls if not call.startswith("unexpected org.freedesktop.portal.Settings.")]


def case(name, mode, program, expected, desktop=ONE):
    """`expected` checks the calls the portal got."""
    global failures
    if only not in (None, name) or (only is None and name == "silent"):
        return
    output, calls = run(mode, program, 170 if name == "silent" else 60, desktop)
    ok = "PASSED " + program[0] in output and "FAIL" not in output and expected(calls)
    failures += not ok
    print("%s: %s" % ("PASS" if ok else "FAIL", name))
    if not ok or only:
        print("".join("    " + line + "\n" for line in output.splitlines() + ["portal: " + ", ".join(calls)]), end="")
    sys.stdout.flush()


asked = ["Get", "CreateSession", "SelectDevices", "OPTION types 3", "SelectSources", "OPTION types 1", "OPTION multiple 1",
         "Start"]


def keys(calls):
    return [tuple(map(int, call.split()[1:])) for call in calls if call.startswith("KEY")]


a, s, shift, command = 30, 31, 42, 125
other = [(a, 1), (a, 0), (shift, 1), (a, 1), (shift, 0), (shift, 1), (a, 0), (shift, 0),
         (command, 1), (s, 1), (s, 0), (command, 0), (a, 1), (a, 0),
         (command, 1), (s, 1), (command, 0), (command, 1), (s, 0), (command, 0), (command, 1), (command, 0),
         (shift, 1), (shift, 0)]


def symbols(calls):
    return [call.split()[1] for call in calls if call.startswith("SYMBOL")]


# Each pressed and released, whether the layout has it or not.
typed = [symbol for symbol in ("0x51", "0xe9", "0x1006f22", "0x101f600", "0xff0d") for _ in range(2)]


def pointer(calls):
    return [call for call in calls if call.split()[0] in ("MOVE", "BUTTON", "WHEEL", "AXIS")]


left, right, side = "BUTTON 0x110 ", "BUTTON 0x111 ", "BUTTON 0x113 "
corner = "MOVE 1 10 20"
clicks = ["MOVE 1 200 100", "MOVE 1 210.5 110", left + "1", "MOVE 1 220 120", "MOVE 1 220 120", left + "0",
          corner, right + "1", corner, right + "0", corner, side + "1", corner, side + "0",
          corner, "WHEEL 0 -1", "WHEEL 0 -1", "WHEEL 1 1", corner, "AXIS 0 25", "MOVE 1 30 40", left + "1", left + "0"]

case("preflight", "allow", ["preflight", "1"], lambda calls: calls == ["Get"])
case("no portal", None, ["preflight", "0"], lambda calls: True)
case("no keyboard to be had", "pointer", ["preflight", "0"], lambda calls: calls == ["Get"])
case("keyboard only, preflight", "keyboard", ["preflight", "1"], lambda calls: calls == ["Get"])
# Without a pointer no mouse event is posted, so neither is the Command key that one of them is posted with.
case("keyboard only", "keyboard", ["other"],
     lambda calls: keys(calls) == other[:20] + other[22:] and pointer(calls) == [] and symbols(calls) == typed)
case("other programs", "allow", ["other"],
     lambda calls: calls[:8] == asked and keys(calls) == other and pointer(calls) == clicks and symbols(calls) == typed)
case("nothing overtakes a key", "allow", ["order"],
     lambda calls: len(keys(calls)) == 16 and len(symbols(calls)) == 8 and "OVERTAKES A KEY" not in calls)
case("small letters", "allow", ["fast"], lambda calls: len(keys(calls)) == 200 and len(symbols(calls)) == 200)
# The keys went out and came back: the program got them from the compositor.
case("own window", "allow", ["own"], lambda calls: calls[:8] == asked and len(keys(calls)) == 14)
case("keys with an older time", "stale", ["own"], lambda calls: calls[:8] == asked and len(keys(calls)) == 14)
case("strings", "allow", ["strings"], lambda calls: len(symbols(calls)) == 28)
case("a key refused", "picky", ["picky"], lambda calls: len(keys(calls)) == 4)
case("read late", "allow", ["late"], lambda calls: len(keys(calls)) == 60)
case("refused", "deny", ["ended"], lambda calls: calls == asked)
# The pointer can be used all the same.
case("keyboard not given", "nokeys", ["ended"],
     lambda calls: calls == asked + ["MOVE 1 200 500", left + "1", "MOVE 1 200 500", left + "0"])
case("session closed", "closes", ["ended"], lambda calls: calls == asked + ["KEY 30 1"])
case("portal gone", "leaves", ["ended"], lambda calls: calls == asked + ["KEY 30 1"])
case("own window, mouse", "allow", ["mouse"],
     lambda calls: sum(not call.startswith("MOVE") for call in pointer(calls)) == 10)

case("a warp does not ask", "allow", ["warp", "0"], lambda calls: calls == [])
warped = "MOVE 1 300 200"
case("warps", "allow", ["warp", "1"],
     lambda calls: calls[:8] == asked and pointer(calls) == [warped, warped, left + "1", warped, left + "0", warped,
                                                             "WHEEL 0 -1", "MOVE 1 310 210", "MOVE 1 200 500",
                                                             "MOVE 1 600 300", "MOVE 1 210 510"])
within, click = "MOVE 1 200 500", ["MOVE 1 600 300", left + "1", "MOVE 1 600 300", left + "0"]
case("clicks and warps right after a warp", "allow", ["warpclick"],
     lambda calls: pointer(calls) == [within] + click + [within] + click + [within, "MOVE 1 240 540", "WHEEL 0 -1"] +
     20 * [within, "MOVE 1 400 400", "MOVE 1 450 375", "MOVE 1 500 350", "MOVE 1 550 325", "MOVE 1 600 300"])
case("the portal takes its time", "slow", ["slow"], lambda calls: pointer(calls)[-1] == "MOVE 1 1000 100")
case("thousands to another program", "allow", ["many"], lambda calls: len(pointer(calls)) == 9108)
case("the user clicks there too", "user", ["user"], lambda calls: len(pointer(calls)) == 4)


def places(name, mode, outputs, size, streams, points, moves, multiple=True):
    """Where the pointer goes on the streams for places in CoreGraphics' space, whose origin is the main display's. At a
    place that is not certain there is no click and no scrolling either; the first of the points is there or none is."""
    moves = ["MOVE " + move for move in moves]
    at_first = moves[:1] + [left + "1"] + moves[:1] + [left + "0"] + moves[:1] + ["WHEEL 0 -1"] if moves else []
    case(name, mode, ["points"] + [str(n) for point in points for n in point],
         lambda calls: ("OPTION multiple 1" in calls) == multiple and pointer(calls) == moves + at_first + ["WHEEL 0 1"],
         (outputs, size, streams))


hd = "mode --custom 1920x1080 "
places("scale 2", "allow", ["resolution 1280x720 scale 2"], "640x360", ["1,0,0,640,360,0"],
       [(600, 300), (639.5, 359.5), (700, 300), (100, 400)], ["1 600 300", "1 639.5 359.5"])
# A stream in pixels is not the display in points, nor a part of it.
places("scale 2, size in pixels", "allow", ["resolution 1280x720 scale 2"], "640x360", ["1,0,0,1280,720,0"],
       [(600, 300)], [])
# The last output is the first that sway announces, and so the main display.
rotated = [hd + "transform 90 position 0 0", hd + "position 1080 0"]
points = [(10, 20), (-1000, 1500), (1919, 1079), (10, 1200), (-1081, 5)]
places("a rotated display to the left", "allow", rotated, "3000x1920", ["1,1080,0,1920,1080,0", "2,0,0,1080,1920,0"],
       points, ["1 10 20", "2 80 1500", "1 1919 1079"])
places("the same with positions", "allow", rotated, "3000x1920", ["1,1080,0,1920,1080,1", "2,0,0,1080,1920,1"],
       points, ["1 10 20", "2 80 1500", "1 1919 1079"])
alike = [hd + "position 0 0", hd + "position 0 1080"]
places("two displays of a size, one stream", "allow", alike, "1920x2160",
       ["1,0,1080,1920,1080,0", "2,0,0,1920,1080,0"],
       [(10, 20), (30, -1000)], ["99 10 1100", "99 30 80"], False)
places("two displays of a size, with positions", "one", alike, "1920x2160",
       ["1,0,1080,1920,1080,1", "2,0,0,1920,1080,1"],
       [(10, 20), (30, -1000)], ["1 10 20"], False)
# Which of the two it is cannot be known: only what names no place is posted.
places("two displays of a size, one of them shared", "one", alike, "1920x2160",
       ["1,0,1080,1920,1080,0", "2,0,0,1920,1080,0"], [(10, 20), (30, -1000)], [], False)

case("silent", "silent", ["silent"], lambda calls: calls == asked)

if failures:
    print("FAILED %d, see %s" % (failures, work))
else:
    shutil.rmtree(work)
    print("ALL PASSED")
sys.exit(1 if failures else 0)
