#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Host side of ../coregraphics-portal-displays.m: a private KWin with two monitors, the main one on the right, and a
# stand-in for the ScreenCast portal that shares a red picture as the main monitor and a blue one as the other. KWin only
# provides the monitors, nothing is captured from it.
#
#   run.py GUEST-BINARY [both|main|other|scaled|nopos|refused|rate|desktop|placed|part|small]...
#
# As a real portal, the stand-in shares one monitor only unless the program asks to let the user choose several; every case
# fails when it does not ask. `both` (the default) shares both monitors. With `main` and `other` the user shares only that
# one, and the other display must have no picture. With `scaled` both are shared, with two pixels for each point. With
# `nopos` the user shares the main one and the portal tells no positions, so both displays have its picture. With
# `refused` the user says no. `rate` is for ../cg-display-stream-frame-time.m: the main monitor sends 100 pictures, about
# 30 in a second, and then is still.
#
# In `desktop`, `placed`, `part` and `small` the other monitor is smaller, with two pixels for each point, and stands lower on
# the left of the main one. `desktop` shares the whole desktop, whose position is not told, and each display has its own part
# of the picture. `placed` does too, with a position and two pixels for each point. With `part` a part of the desktop is
# shared, of which it is not known where it is, so no display has a picture. With `small` the other monitor is shared without a
# position, so the main display has no picture.
#
# Needs a Darling with ENABLE_PIPEWIRE_CAPTURE (DARLING names the launcher, default: darling), kwin_wayland,
# kscreen-doctor, dbus-daemon, pipewire, wireplumber, python3-gi and a C compiler with the PipeWire headers.
import os
import re
import signal
import socket
import subprocess
import sys
import tempfile
import time

WIDTH, HEIGHT = 1280, 800
PICTURES = "100"  # of the case `rate`
MONITORS = {"main": ("ff0000", WIDTH), "other": ("0000ff", 0)}  # colour and x of the place on the desktop
SMALL = 200  # y of the smaller other monitor

PORTAL = """<node><interface name="org.freedesktop.portal.ScreenCast">
<method name="CreateSession"><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
<method name="SelectSources"><arg type="o" direction="in"/><arg type="a{sv}" direction="in"/><arg type="o" direction="out"/></method>
<method name="Start"><arg type="o" direction="in"/><arg type="s" direction="in"/><arg type="a{sv}" direction="in"/>
<arg type="o" direction="out"/></method>
<method name="OpenPipeWireRemote"><arg type="o" direction="in"/><arg type="a{sv}" direction="in"/><arg type="h" direction="out"/></method>
<property name="AvailableSourceTypes" type="u" access="read"/><property name="AvailableCursorModes" type="u" access="read"/>
<property name="version" type="u" access="read"/></interface></node>"""


def portal(streams):
    """The stand-in portal, which grants every request: NODE:X:WIDTH:HEIGHT for each stream, X empty when its place is not told."""
    multiple = {}  # by session, what SelectSources asked for
    from gi.repository import Gio, GLib

    def call(bus, sender, path, interface, method, parameters, invocation):
        arguments = parameters.unpack()
        if method == "OpenPipeWireRemote":
            remote = socket.socket(socket.AF_UNIX)
            remote.connect(os.environ["XDG_RUNTIME_DIR"] + "/pipewire-0")
            fds = Gio.UnixFDList()
            invocation.return_value_with_unix_fd_list(GLib.Variant("(h)", (fds.append(remote.fileno()),)), fds)
            return
        options, results = arguments[-1], {}
        base = "/org/freedesktop/portal/desktop/%s/" + sender[1:].replace(".", "_") + "/"
        request = base % "request" + options["handle_token"]
        if method == "SelectSources":
            multiple[arguments[0]] = options.get("multiple", False)
            print("SelectSources multiple=%s" % multiple[arguments[0]], flush=True)
        if method == "CreateSession":
            results["session_handle"] = GLib.Variant("s", base % "session" + options["session_handle_token"])
        elif method == "Start":
            found = []
            chosen = streams if multiple.get(arguments[0]) else streams[:1]
            for node, x, width, height in (stream.split(":") for stream in chosen):
                properties = {"size": GLib.Variant("(ii)", (int(width), int(height))), "source_type": GLib.Variant("u", 1)}
                if x:
                    properties["position"] = GLib.Variant("(ii)", (int(x), 0))
                found.append((int(node), properties))
            results["streams"] = GLib.Variant("a(ua{sv})", found)
        invocation.return_value(GLib.Variant("(o)", (request,)))
        bus.emit_signal(sender, request, "org.freedesktop.portal.Request", "Response", GLib.Variant("(ua{sv})", (method == "Start" and not streams, results)))

    def acquired(bus, name):
        bus.register_object("/org/freedesktop/portal/desktop", Gio.DBusNodeInfo.new_for_xml(PORTAL).interfaces[0], call,
                            lambda bus, sender, path, interface, name: GLib.Variant(
                                "u", {"AvailableSourceTypes": 1, "AvailableCursorModes": 3, "version": 5}[name]), None)

    Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.portal.Desktop", Gio.BusNameOwnerFlags.NONE, acquired, None, None)
    GLib.MainLoop().run()


def wait_for(condition, what):
    end = time.time() + 20
    while time.time() < end:
        result = condition()
        if result:
            return result
        time.sleep(0.2)
    sys.exit("FAIL: " + what)


def run(case, program, source, work):
    runtime = os.path.join(work, case)
    os.mkdir(runtime, 0o700)
    # Nothing that names a display or a media server of the caller reaches the private ones.
    env = {key: value for key, value in os.environ.items() if key not in (
        "DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "PIPEWIRE_REMOTE", "PIPEWIRE_RUNTIME_DIR", "PULSE_SERVER")}
    env.update(HOME=runtime, XDG_RUNTIME_DIR=runtime, XDG_CONFIG_HOME=runtime + "/config", XDG_STATE_HOME=runtime + "/state",
               XDG_DATA_HOME=runtime + "/data", XDG_CACHE_HOME=runtime + "/cache",
               DBUS_SESSION_BUS_ADDRESS="unix:path=" + runtime + "/bus", QT_QPA_PLATFORM="wayland")
    wireplumber = runtime + "/config/wireplumber/wireplumber.conf.d"
    os.makedirs(wireplumber)
    with open(wireplumber + "/90-no-hardware.conf", "w") as f:
        f.write("wireplumber.profiles = { main = { monitor.alsa = disabled monitor.alsa-midi = disabled monitor.bluez = disabled "
                "monitor.bluez-midi = disabled monitor.v4l2 = disabled monitor.libcamera = disabled } }\n")
    # Without service directories, so that nothing of the host is started on the bus.
    with open(runtime + "/bus.conf", "w") as f:
        f.write('<busconfig><type>session</type><listen>unix:path=%s/bus</listen><policy context="default"><allow '
                'send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>' % runtime)
    children = []

    def start(*command, **more):
        log = open(os.path.join(runtime, os.path.basename(command[0]) + ".log"), "a")
        children.append(subprocess.Popen(command, env=dict(env, **more), stdin=subprocess.DEVNULL, stderr=log,
                                         stdout=subprocess.PIPE if command[0] == source else log, text=True))
        return children[-1]

    def outputs(*settings):
        text = subprocess.run(["kscreen-doctor"] + (list(settings) or ["-o"]), env=dict(env, WAYLAND_DISPLAY="displays"),
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True).stdout
        return re.findall(r"Output: \d+ (\S+)", re.sub(r"\x1b\[[0-9;]*m", "", text))

    try:
        start("dbus-daemon", "--config-file=" + runtime + "/bus.conf", "--nofork")
        wait_for(lambda: os.path.exists(runtime + "/bus"), "no bus")
        # KWin starts before PipeWire, so that it has nothing to cast into.
        start("kwin_wayland", "--virtual", "--no-lockscreen", "--no-global-shortcuts", "--output-count", "2", "--width",
              str(WIDTH), "--height", str(HEIGHT), "--socket", "displays", KWIN_COMPOSE="Q")
        wait_for(lambda: os.path.exists(runtime + "/displays"), "no compositor")
        # By name: the guest's main display is the output KWin announces first, Virtual-0, while kscreen-doctor lists the
        # outputs by priority.
        first, second = sorted(wait_for(lambda: len(outputs()) == 2 and outputs(), "no two monitors"))
        if case in ("desktop", "placed", "part", "small"):
            outputs("output.%s.scale.2" % second, "output.%s.position.%d,0" % (first, WIDTH // 2),
                    "output.%s.position.0,%d" % (second, SMALL))
        else:
            outputs("output.%s.position.%d,0" % (first, WIDTH), "output.%s.position.0,0" % second)
        start("pipewire")
        wait_for(lambda: os.path.exists(runtime + "/pipewire-0"), "no PipeWire")
        start("wireplumber")
        time.sleep(1)
        shared = ["main"] if case in ("rate", "nopos") else [name for name in MONITORS if case in ("both", "scaled", name)]
        streams = []
        for name in shared:
            pixels = 2 if case == "scaled" else 1
            picture = ["0", PICTURES] if case == "rate" else [MONITORS[name][0]]
            node = start(source, str(WIDTH * pixels), str(HEIGHT * pixels), *picture).stdout.readline().strip()
            streams.append("%s:%s:%d:%d" % (node, "" if case == "nopos" else MONITORS[name][1], WIDTH, HEIGHT))
        if case in ("desktop", "placed", "part", "small"):
            pixels = 2 if case == "placed" else 1
            width, height = {"part": (1500, 700), "small": (WIDTH // 2, HEIGHT // 2)}.get(case, (WIDTH * 3 // 2, HEIGHT))
            picture = [width * pixels, height * pixels, MONITORS["other"][0] if case == "small" else "00ff00", 0]
            if case in ("desktop", "placed"):
                picture += [WIDTH // 2 * pixels, 0, WIDTH * pixels, HEIGHT * pixels, MONITORS["main"][0]]
                picture += [0, SMALL * pixels, WIDTH // 2 * pixels, HEIGHT // 2 * pixels, MONITORS["other"][0]]
                shared = list(MONITORS)
            elif case == "small":
                shared = ["other"]
            node = start(source, *map(str, picture)).stdout.readline().strip()
            streams = ["%s:%s:%d:%d" % (node, "0" if case == "placed" else "", width, height)]
        start(sys.executable, os.path.abspath(__file__), "--portal", *streams)
        time.sleep(1)
        guest = ["WAYLAND_DISPLAY=" + runtime + "/displays", "XDG_RUNTIME_DIR=" + runtime, "DARLING_APPKIT_BACKEND=wayland",
                 "DBUS_SESSION_BUS_ADDRESS=" + env["DBUS_SESSION_BUS_ADDRESS"]]
        print("shared: " + case, flush=True)
        if case == "nopos":
            colours = [MONITORS["main"][0]] * len(MONITORS)
        else:
            colours = [MONITORS[name][0] if name in shared else "refused" if case == "refused" else "none" for name in MONITORS]
        # The guest must find the media daemon of the test, not the one of the caller's session.
        caller = {key: value for key, value in os.environ.items() if key not in ("PIPEWIRE_REMOTE", "PIPEWIRE_RUNTIME_DIR")}
        passed = subprocess.run(["timeout", "-s", "KILL", "60", os.environ.get("DARLING", "darling"), "shell", "env"] + guest +
                              ["/Volumes/SystemRoot" + program] +
                              ([PICTURES] if case == "rate" else colours),
                              stdin=subprocess.DEVNULL, env=caller).returncode == 0
        with open(os.path.join(runtime, os.path.basename(sys.executable) + ".log")) as f:
            asked = re.findall(r"SelectSources multiple=(\w+)", f.read())
        if not asked or "False" in asked:
            print("FAIL: SelectSources multiple: %s" % (", ".join(asked) or "not called"))
            return False
        print("PASS: SelectSources multiple: " + ", ".join(asked))
        return passed
    finally:
        for child in reversed(children):
            child.send_signal(signal.SIGTERM)
            child.wait()


def main():
    work = tempfile.mkdtemp(prefix="portal-displays-", dir=os.environ.get("TMPDIR"))
    source = os.path.join(work, "source")
    flags = subprocess.run(["pkg-config", "--cflags", "--libs", "libpipewire-0.3"], stdout=subprocess.PIPE, text=True,
                           check=True).stdout.split()
    subprocess.run(["cc", "-o", source, os.path.join(os.path.dirname(os.path.abspath(__file__)), "source.c")] + flags, check=True)
    results = [run(case, os.path.abspath(sys.argv[1]), source, work) for case in sys.argv[2:] or ["both"]]
    print("OK" if all(results) else "FAILED")
    return not all(results)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--portal"]:
        portal(sys.argv[2:])
    else:
        sys.exit(main())
