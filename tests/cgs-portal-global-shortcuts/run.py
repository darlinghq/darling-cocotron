#!/usr/bin/env python3
# Copyright (C) 2026 Lubos Dolezel
#
# Licensed under the MIT license, the same as the rest of this project.
#
# Host side of the GlobalShortcuts Carbon hot key test: a private session bus
# with a fake portal (fake-portal.c) and the guest program
# ../carbon-hotkeys-portal.m. The guest must receive a Carbon press and release
# while no window of its own has the keyboard focus. Then programs that share an
# app id are started one after another on a portal that stores the user's keys.
#
#   run.py GUEST-BINARY
#
# Needs a Wayland compositor (WAYLAND_DISPLAY, with XDG_RUNTIME_DIR), dbus-daemon,
# wayland-scanner, a C compiler with the headers of libdbus-1, libwayland-client and
# libxkbcommon, and `darling` on PATH (DPREFIX as usual).
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

failures = 0


def check(ok, what):
    global failures
    print(("PASS: " if ok else "FAIL: ") + what)
    if not ok:
        failures += 1


if "WAYLAND_DISPLAY" not in os.environ:
    print("SKIP: a Wayland compositor is needed for the CoreGraphics backend")
    sys.exit(0)

binary = os.path.abspath(sys.argv[1])
here = os.path.dirname(os.path.abspath(__file__))
work = tempfile.mkdtemp(prefix="cgs-global-shortcuts.", dir=os.environ.get("TMPDIR"))
flags = subprocess.run(["pkg-config", "--cflags", "--libs", "dbus-1"], stdout=subprocess.PIPE,
                       text=True, check=True).stdout.split()
fake = os.path.join(work, "fake-portal")
subprocess.run(["cc", "-o", fake, os.path.join(here, "fake-portal.c")] + flags, check=True)

# The bus can start the fake portal, and nothing of the desktop.
PORTAL_NAME = "org.freedesktop.portal.Desktop"
mode_file = os.path.join(work, "arguments")
services = os.path.join(work, "services")
os.mkdir(services)
with open(os.path.join(services, PORTAL_NAME + ".service"), "w") as f:
    f.write("[D-BUS Service]\nName=%s\nExec=%s\n" % (PORTAL_NAME, fake))

bus_config = os.path.join(work, "bus.conf")
with open(bus_config, "w") as f:
    f.write("""<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=/tmp</listen>
  <servicedir>%s</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
""" % services)

address = "unix:abstract=darling-global-shortcuts-%d" % os.getpid()
started = subprocess.run(["dbus-daemon", "--config-file=" + bus_config, "--address=" + address,
                          "--print-pid", "--fork"], stdout=subprocess.PIPE, text=True, check=True)
bus_pid = int(started.stdout.split()[0])


def on_bus(method, *parameters):
    return subprocess.run(["dbus-send", "--bus=" + address, "--print-reply", "--dest=org.freedesktop.DBus", "/",
                           "org.freedesktop.DBus." + method] + list(parameters), stdout=subprocess.PIPE, text=True).stdout


startable = set(re.findall('string "(.*)"', on_bus("ListActivatableNames")))
if startable != {"org.freedesktop.DBus", PORTAL_NAME}:
    os.kill(bus_pid, 15)
    sys.exit("the bus can start other services: %s" % sorted(startable))


class Portal:
    """The portal. The bus starts it, and another one when the name is called after its end."""

    def __init__(self, name, *mode):
        self.log = os.path.join(work, name)
        os.mkfifo(self.log + ".user")
        self.user = os.open(self.log + ".user", os.O_RDWR)
        with open(mode_file, "w") as f:
            f.write("\n".join((self.log, "300") + mode) + "\n")
        on_bus("StartServiceByName", "string:" + PORTAL_NAME, "uint32:0")
        wait_for(lambda: os.path.exists(self.log) and "READY" in open(self.log).read())

    def say(self, line):
        os.write(self.user, (line + "\n").encode())

    def terminate(self):
        os.unlink(mode_file)
        pid = re.findall("^READY (.*)", open(self.log).read(), re.M)[-1]
        if os.path.exists("/proc/" + pid):
            os.kill(int(pid), 15)
        wait_for(lambda: not os.path.exists("/proc/" + pid))
        os.close(self.user)


def start_portal(name, *mode):
    portal = Portal(name, *mode)
    return portal, portal.log


def start_guest(out, program, *arguments):
    guest_env = [
        "DBUS_SESSION_BUS_ADDRESS=" + address,
        "DARLING_APPKIT_BACKEND=wayland",
        "WAYLAND_DISPLAY=" + os.environ["WAYLAND_DISPLAY"],
        "XDG_RUNTIME_DIR=" + os.environ.get("XDG_RUNTIME_DIR", ""),
    ]
    with open(out, "w") as f:
        return subprocess.Popen(["timeout", "-s", "KILL", "60", "darling", "shell", "env"] + guest_env +
                                ["/Volumes/SystemRoot" + program] + list(arguments),
                                stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT)


def grabbed():
    """The keys that the desktop takes from all programs now, and since when."""
    last = [line.split() for line in open(log).read().splitlines() if line.startswith("GRABBED")][-1:]
    return (float(last[0][1]), last[0][2:]) if last else (0, [])


def wait_for(condition, seconds=15):
    end = time.time() + seconds
    while time.time() < end and not condition():
        time.sleep(0.02)
    return condition()


def is_bound(trigger):
    """Whether the keys are a shortcut, and the program has the answer to BindShortcuts."""
    since = open(log).read().rpartition("CALL BindShortcuts")[2]
    return trigger in grabbed()[1] and "RESPONSE" in since and "CreateSession" not in since


def press(trigger):
    """The user presses the keys, once they are a shortcut."""
    wait_for(lambda: is_bound(trigger))
    portal.say("press " + trigger)


def run_guest(program, *arguments, keys=()):
    out = os.path.join(work, "guest.out")
    guest = start_guest(out, program, *arguments)
    for trigger in keys:
        press(trigger)
    guest.wait()
    return open(out, errors="replace").read()


portal, log = start_portal("portal.log")
result = run_guest(binary)
portal.terminate()
calls = open(log).read()

check("CALL Register" in calls, "the portal client associates the process with an app id")
check("CALL CreateSession" in calls, "a GlobalShortcuts session is created")
check("CALL BindShortcuts session=/org/freedesktop/portal/desktop/session/" in calls,
      "the bound shortcuts use the session the portal returned")
control_trigger = re.search(r"SHORTCUT .*\n(?:  .*\n)*?  preferred_trigger=(CTRL\+[A-Za-z0-9_]+)\n", calls)
shift_trigger = re.search(r"SHORTCUT .*\n(?:  .*\n)*?  preferred_trigger=(CTRL\+SHIFT\+[A-Za-z0-9_]+)\n", calls)
check(control_trigger is not None,
      "Control+A is offered with a well-formed XDG trigger: %r" %
      (control_trigger.group(1) if control_trigger else None))
check(shift_trigger is not None,
      "Control+Shift+A is offered with a well-formed XDG trigger: %r" %
      (shift_trigger.group(1) if shift_trigger else None))
check("SIGNAL Activated " in calls and "SIGNAL Deactivated " in calls,
      "the fake portal sent activation and deactivation")

check("READY" in result, "the guest registered its hot keys")
check("seen: P1 R1" in result, "only the bound shortcut reaches Carbon, once per activation: %r" %
      ([line for line in result.splitlines() if line.startswith("seen:")],))
check("ALL PASSED" in result and "FAIL" not in result, "the guest's Carbon contract checks passed: %r" %
      ([line for line in result.splitlines() if line.startswith(("ALL", "FAILED", "FAIL"))],))


def bundle(name, identifier):
    """The program in a bundle of its own. The executables have the same name."""
    contents = os.path.join(work, name + ".app", "Contents")
    os.makedirs(os.path.join(contents, "MacOS"))
    with open(os.path.join(contents, "Info.plist"), "w") as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>'
                "<key>CFBundleExecutable</key><string>hotkeys</string>"
                "<key>CFBundleIdentifier</key><string>%s</string></dict></plist>\n" % identifier)
    return shutil.copy(binary, os.path.join(contents, "MacOS", "hotkeys"))


# KEY:MODIFIERS of Carbon: 4096 is Control, 512 Shift, 2048 Option, and 1 none that a hot key can have.
first = bundle("First", "org.darlinghq.test.first")
second = bundle("Second", "org.darlinghq.test.second")
other = shutil.copy(binary, os.path.join(work, "other"))
portal, log = start_portal("stored.log", "stored")
for what, program, arguments, keys in (
        ("a program gets its key", first, ["P1 R1", "21:4608"], ["CTRL+SHIFT+4"]),
        ("a second program with the same app id gets its own", second, ["P1 R1", "49:4096"], ["CTRL+space"]),
        ("so does one without a bundle identifier", other, ["P1 R1", "38:4096"], ["CTRL+j"]),
        ("the first program gets its key when it is started again", first, ["P1 R1", "21:4608"], ["CTRL+SHIFT+4"]),
        ("each hot key gets its key when a new one is registered before it", first,
         ["P1 R1 P2 R2", "40:4096", "21:4608"], ["CTRL+k", "CTRL+SHIFT+4"]),
        ("two hot keys with the same keys both get it", other, ["P1 P2 R1 R2", "38:4096", "38:4097"], ["CTRL+j"]),
        ("a function key needs no modifier", first, ["P1 R1", "96:0", "53:0"], ["F5"])):
    result = run_guest(program, *arguments, keys=keys)
    check("ALL PASSED" in result, "%s: %r" % (what, [line for line in result.splitlines() if line.startswith("seen:")]))
portal.terminate()
calls = open(log).read()
offers = [re.findall(r"^SHORTCUT (.*)", bind, re.M) for bind in calls.split("CALL BindShortcuts")[1:]]
check(all("SHORTCUT darling-" + part in calls for part in ("org.darlinghq.test.first-", "org.darlinghq.test.second-", "other-"))
      and all(len(set(ids)) == len(ids) for ids in offers), "a shortcut ID names its program, and one is offered once")
check("-96-0\n" in calls and "-53-0\n" not in calls, "F5 is offered without a modifier, Escape is not")
check("description=hotkeys: hot key Ctrl+Shift+4\n" in calls and "description=other: hot key Ctrl+J\n" in calls,
      "the description names the program and its keys")

# IDs were darling-<uid> once. The new ones get the keys that the old ones have.
for name, stored, arguments, keys in (
        ("one hot key", ["darling-1=CTRL+space"], ["P1 R1", "49:4096"], ["CTRL+space"]),
        ("three hot keys, one of them without a key",
         ["darling-1=CTRL+SHIFT+4", "darling-2=CTRL+ALT+SHIFT+4", "darling-3="],
         ["P1 R1 P2 R2 P3 R3", "21:4608", "21:6656", "49:2048"], ["CTRL+SHIFT+4", "CTRL+ALT+SHIFT+4", "ALT+space"])):
    portal, log = start_portal("old-%d.log" % len(stored), "stored", *stored)
    for start in ("first", "second"):
        result = run_guest(first, *arguments, keys=keys)
        check("ALL PASSED" in result, "%s with old IDs, %s start: %r" %
              (name, start, [line for line in result.splitlines() if line.startswith("seen:")]))
    portal.terminate()

portal, log = start_portal("removed.log", "stored", "darling-org.darlinghq.test.first-49-40000=")
result = run_guest(first, "P1 R1", "49:4096")
check("seen: \n" in result, "a key that the user removed stays removed")
portal.terminate()

# The seat has a keyboard as long as a virtual one is there.
keys = os.path.join(work, "virtual-keyboard-keys")
protocol = os.path.join(here, "..", "wayland-virtual-keyboard.xml")
subprocess.run(["wayland-scanner", "client-header", protocol, os.path.join(work, "virtual-keyboard-client.h")], check=True)
subprocess.run(["wayland-scanner", "private-code", protocol, os.path.join(work, "protocol.c")], check=True)
subprocess.run(["cc", "-I" + work, "-o", keys, os.path.join(here, "..", "virtual-keyboard-keys.c"),
                os.path.join(work, "protocol.c"), "-lwayland-client", "-lxkbcommon"], check=True)
keyboard = subprocess.Popen([keys, "0", "w300000"])


def type_keys():
    subprocess.run([keys, "50", "29:1", "57:1", "57:0", "29:0"])  # Control+Space


def run_window(seconds, *actions):
    """Runs the program with a window and Control+Space as its hot key, and does the actions after that time."""
    out = os.path.join(work, "guest.out")
    guest = start_guest(out, first, "window", "P1 R1", "49:4096")
    wait_for(lambda: "READY" in open(out, errors="replace").read())
    time.sleep(seconds)
    for action in actions:
        action()
        time.sleep(0.5)
    guest.wait()
    return re.findall("^seen: (.*)", open(out, errors="replace").read(), re.M)


# The desktop names the trigger that was asked for even if the key belongs to another program.
portal, log = start_portal("conflict.log", "stored", "elsewhere/another=CTRL+space")
seen = run_window(3, type_keys)
check("SETTINGS" in open(log).read() and not re.search("^GRABBED .*CTRL.space", open(log).read(), re.M), "a key that another app id has is not given")
check(seen == ["P1 R1"], "the program gets a hot key without a key of the desktop from its own window: %r" % seen)
portal.terminate()

# A desktop may take the key and still leave it to the window with the keyboard: one press, reported twice.
for what, actions in (("window first", (type_keys, lambda: press("CTRL+space"))),
                      ("portal first", (lambda: press("CTRL+space"), type_keys))):
    portal, log = start_portal(what.replace(" ", "-") + ".log", "stored")
    seen = run_window(3, *actions)
    check(open(log).read().count("SIGNAL Activated") == 1 and seen == ["P1 R1"],
          "the first press of a new hot key arrives once, %s: %r" % (what, seen))
    portal.terminate()

# The program ended after it had its old IDs forgotten, before it offered the new ones.
portal, log = start_portal("placeholder.log", "stored", "darling-0=")
for start in ("first", "second"):
    result = run_guest(first, "P1 R1", "49:4096", keys=["CTRL+space"])
    stored = re.findall("^STORED (.*)", open(log).read().rpartition("SETTINGS")[2], re.M)
    check("ALL PASSED" in result and stored == ["terminal/darling-org.darlinghq.test.first-49-40000=CTRL+space"],
          "a left placeholder is forgotten, %s start: %s" % (start, stored))
portal.terminate()

# The portal ends at a call of the program, and the next one is there at once.
portal, log = start_portal("restart.log", "stored", "known=hotkeys", "deaths=1", "hotkeys/darling-1=CTRL+space",
                           "hotkeys/another-program=CTRL+j")
result = run_guest(first, "P1 R1", "49:4096", keys=["CTRL+space"])
calls = open(log).read()
check("ABORT as asked" in calls, "the portal ended")
check("terminal/" not in calls and re.search("^STORED hotkeys/darling-org.darlinghq.test.first-49-40000=CTRL.space$", calls, re.M),
      "the program has its app id at the next portal too: %s" % sorted(set(re.findall("^STORED (.*)", calls, re.M))))
check("ALL PASSED" in result, "and gets its key: %r" % [line for line in result.splitlines() if line.startswith("seen:")])
portal.terminate()

portal, log = start_portal("deaths.log", "stored", "deaths=9")
seen = run_window(5, type_keys)
check(open(log).read().count("ABORT") == 3, "a portal that ends at each call is left alone after the third time: %d" %
      open(log).read().count("ABORT"))
check(seen == ["P1 R1"], "the hot key still works in the program's window: %r" % seen)
portal.terminate()

# Two programs with one app id at the same time.
portal, log = start_portal("both.log", "stored")
outs = [os.path.join(work, name) for name in ("both-1.out", "both-2.out")]
guests = [start_guest(outs[0], first, "P1 R1", "21:4608")]
wait_for(lambda: "CTRL+SHIFT+4" in grabbed()[1])
guests.append(start_guest(outs[1], second, "P1 R1", "49:4096"))
wait_for(lambda: "CTRL+space" in grabbed()[1])
press("CTRL+SHIFT+4")
press("CTRL+space")
for guest in guests:
    guest.wait()
check(all("ALL PASSED" in open(out, errors="replace").read() for out in outs),
      "each of two running programs with one app id gets its key")
for what, program, arguments, key in (("first", first, "21:4608", "CTRL+SHIFT+4"), ("second", second, "49:4096", "CTRL+space")):
    check("ALL PASSED" in run_guest(program, "P1 R1", arguments, keys=[key]), "so does the %s, started again" % what)
portal.terminate()

keyboard.terminate()
keyboard.wait()
empty = [name for name in sorted(os.listdir(work))
         if name.endswith(".log") and "ABORT empty list" in open(os.path.join(work, name)).read()]
check(not empty, "the portal never got an empty list: %s" % empty)

try:
    os.kill(bus_pid, 15)
except ProcessLookupError:
    pass

print("FAILED %d" % failures if failures else "ALL PASSED")
sys.exit(1 if failures else 0)
