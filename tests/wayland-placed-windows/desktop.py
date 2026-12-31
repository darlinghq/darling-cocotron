# Copyright (C) 2026 Darling contributors
#
# Private compositors without a real screen for the tests in this directory: KWin or sway, each with an output at the origin
# and a second one with another scale to the right of it, with a virtual pointer and keyboard. Where a window is comes
# from the compositor: from KWin's window list, or from a picture of sway's outputs.
import os
import re
import signal
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "appkit-global-menu"))
from common import Bus, check, finish, read, require_no_lockscreen, start_virtual_input  # noqa: E402,F401

WIDTH, HEIGHT = 1280, 720  # the first output


def wait_until(condition, seconds=10):
    end = time.time() + seconds
    while not condition() and time.time() < end:
        time.sleep(0.1)
    return condition()


def build(work, name, source, protocol, header):
    exe, code = os.path.join(work, name), os.path.join(work, name + "-protocol.c")
    subprocess.run(["wayland-scanner", "client-header", protocol, os.path.join(work, header)], check=True)
    subprocess.run(["wayland-scanner", "private-code", protocol, code], check=True)
    subprocess.run(["cc", "-I", work, "-o", exe, source, code, "-lwayland-client", "-lm"], check=True)
    return exe


class Desktop:
    def __init__(self):
        # A short name: sway's socket in the runtime directory must fit into a socket address.
        self.work = tempfile.mkdtemp(prefix="placed-", dir=os.environ.get("TMPDIR"))
        self.runtime = os.path.join(self.work, "run")
        os.mkdir(self.runtime, 0o700)
        self.bus = Bus(self.work)
        self.env = dict(self.bus.env, XDG_RUNTIME_DIR=self.runtime, XDG_CONFIG_HOME=os.path.join(self.work, "config"),
                        XDG_CACHE_HOME=os.path.join(self.work, "cache"), QT_QPA_PLATFORM="offscreen")
        for name in ("DISPLAY", "WAYLAND_DISPLAY"):
            self.env.pop(name, None)
        self.programs = []
        self.log = os.path.join(self.work, "compositor.log")

    def start(self, command):
        self.compositor = subprocess.Popen(command, env=self.env, stdout=open(self.log, "w"), stderr=subprocess.STDOUT)
        self.env["WAYLAND_DISPLAY"] = wait_until(lambda: next(
            (n for n in sorted(os.listdir(self.runtime)) if re.fullmatch(r"wayland-\d+", n)), None), 30)
        time.sleep(1)

    def close(self):
        for program in self.programs:
            program.stop()
        for process in (self.input, self.compositor):
            process.terminate()
            process.wait()
        self.bus.close()
        print("work directory: " + self.work)

    def send(self, *commands, wait=0.3):
        for command in commands:
            self.input.stdin.write(command + "\n")
            self.input.stdin.flush()
            self.input.stdout.readline()
        time.sleep(wait)


class Kwin(Desktop):
    second = (WIDTH, 0, 1440, 2560)
    gives_keyboard_at_once = True

    def __init__(self):
        super().__init__()
        self.env["KWIN_WAYLAND_NO_PERMISSION_CHECKS"] = "1"
        os.mkdir(self.env["XDG_CONFIG_HOME"])
        with open(os.path.join(self.env["XDG_CONFIG_HOME"], "kwinrc"), "w") as f:
            f.write("[EdgeBarrier]\nEdgeBarrier=0\n")  # it holds the pointer back between two outputs
        self.start(["kwin_wayland", "--virtual", "--no-lockscreen", "--width", str(2 * WIDTH), "--height", str(2 * HEIGHT),
                    "--output-count", "2"])
        require_no_lockscreen(self.compositor)
        subprocess.run(["kscreen-doctor", "output.Virtual-0.scale.2", "output.Virtual-0.position.0,0",
                        "output.Virtual-1.position.%d,0" % WIDTH, "output.Virtual-1.rotation.left"],
                       env=dict(self.env, QT_QPA_PLATFORM="wayland"), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                       timeout=30, check=True)
        time.sleep(1)
        exe = build(self.work, "fake-input", os.path.join(HERE, "..", "kwin-fake-input.c"),
                    os.environ["KWIN_FAKE_INPUT_XML"], "fake-input-client-protocol.h")
        self.input = subprocess.Popen([exe], env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.input.stdout.readline()
        self.scripts = 0

    def stack(self):
        """(x, y, width, height) of every window, the topmost last."""
        before = read(self.log).count("STACK END")
        self.scripts += 1

        def call(path, method, *args):
            return self.bus.call("org.kde.KWin", path, method, *args)
        reply = subprocess.run(["gdbus", "call", "--session", "--dest", "org.kde.KWin", "--object-path", "/Scripting", "--method",
                                "org.kde.kwin.Scripting.loadScript", os.path.join(HERE, "kwin-stack.js"),
                                "stack%d" % self.scripts], env=self.env, stdout=subprocess.PIPE, text=True).stdout
        call("/Scripting/Script" + re.search(r"\d+", reply).group(0), "org.kde.kwin.Script.run")
        wait_until(lambda: read(self.log).count("STACK END") > before)
        lines = re.findall(r"STACK (.*)", read(self.log).split("STACK END")[before])
        return [tuple(round(float(v)) for v in line.split()) for line in lines]

    def place(self, color, width, height):
        return next((w[:2] for w in self.stack() if w[2:] == (width, height)), None)

    def is_above(self, one, other):
        """Whether the first of two windows, which are (color, width, height), is above the second."""
        sizes = [w[2:] for w in self.stack()]
        return one[1:] in sizes and (other[1:] not in sizes or sizes.index(one[1:]) > sizes.index(other[1:]))

    def point(self, x, y):
        self.send("abs %d %d" % (x - 1, y - 1), "rel 1 1")

    def click(self, x, y):
        self.point(x, y)
        self.send("button 272 1", "button 272 0")

    def drag(self, points):
        self.send("abs %d %d" % points[0], "button 272 1")
        # As a tablet of a virtual machine does, and then as a mouse.
        half = len(points) // 2
        for point in points[1:half]:
            self.send("abs %d %d" % point, wait=0.02)
        for (x0, y0), (x1, y1) in zip(points[half - 1:], points[half:]):
            self.send("rel %d %d" % (x1 - x0, y1 - y0), wait=0.02)
        self.send("button 272 0")

    def key(self, code, wait=0.3):
        self.send("key %d 1" % code, "key %d 0" % code, wait=wait)


class Sway(Desktop):
    second = (WIDTH, 0, 800, 600)
    gives_keyboard_at_once = False

    def __init__(self):
        super().__init__()
        self.env.update(WLR_BACKENDS="headless", WLR_RENDERER="pixman", WLR_LIBINPUT_NO_DEVICES="1", WLR_HEADLESS_OUTPUTS="2")
        config = os.path.join(self.work, "sway.conf")
        with open(config, "w") as f:
            # sway announces the output it made last first, which is Darling's main display then.
            f.write("xwayland disable\noutput HEADLESS-2 mode %dx%d position 0 0\n"
                    "output HEADLESS-1 mode 1600x1200 position %d 0 scale 2\n" % (WIDTH, HEIGHT, WIDTH))
        self.start(["sway", "-c", config])
        self.input = start_virtual_input(self.work, self.env, WIDTH + 800, HEIGHT)

    def picture(self):
        path = os.path.join(self.work, "picture.ppm")
        subprocess.run(["grim", "-t", "ppm", path], env=self.env, check=True)
        with open(path, "rb") as f:
            data = f.read()
        head = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", data)
        width, height = int(head.group(1)), int(head.group(2))
        return width, height, data[head.end():], width / (WIDTH + 800)

    def place(self, color, width, height):
        across, down, pixels, scale = self.picture()
        want = bytes.fromhex(color)
        xs, ys = [], []
        for y in range(down):
            row = pixels[y * across * 3:(y + 1) * across * 3]
            at = row.find(want)
            while at >= 0 and at % 3:
                at = row.find(want, at + 1)
            if at < 0:
                continue
            last = row.rfind(want)
            while last % 3:
                last = row.rfind(want, 0, last + 2)
            xs += [at // 3, last // 3 + 1]
            ys += [y, y + 1]
        if not xs:
            return None
        size = (round((max(xs) - min(xs)) / scale), round((max(ys) - min(ys)) / scale))
        place = (round(min(xs) / scale), round(min(ys) / scale))
        # grim blends the edges of an output that it scales up to the scale of the other.
        return place if abs(size[0] - width) <= 1 and abs(size[1] - height) <= 1 else place + size

    def is_above(self, one, other):
        """The first of the two has to be inside the second."""
        return self.place(*one) is not None

    def point(self, x, y):
        self.send("move %d %d" % (x - 1, y - 1), "move %d %d" % (x, y))

    def click(self, x, y):
        self.point(x, y)
        self.send("click")

    def drag(self, points):
        self.send("move %d %d" % points[0], "down")
        for point in points[1:]:
            self.send("move %d %d" % point, wait=0.02)
        self.send("up")

    def key(self, code, wait=0.3):
        self.send("key %d" % code, wait=wait)


class Program:
    """A guest program that does what the lines written to it say, and answers each with DONE."""
    def __init__(self, desktop, path, *args):
        self.log = os.path.join(desktop.work, "program%d.log" % len(desktop.programs))
        self.tag = "%s-%d" % (os.path.basename(desktop.work), len(desktop.programs))
        env = ["WAYLAND_DEBUG=client", "DARLING_APPKIT_BACKEND=wayland", "DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent/bus",
               "XDG_RUNTIME_DIR=" + desktop.runtime,
               "WAYLAND_DISPLAY=" + os.path.join(desktop.runtime, desktop.env["WAYLAND_DISPLAY"])]
        self.process = subprocess.Popen(["timeout", "-s", "KILL", "150", os.environ.get("DARLING", "darling"), "shell", "env"] +
                                        env + ["/Volumes/SystemRoot" + os.path.abspath(path)] + list(args) + [self.tag],
                                        stdin=subprocess.PIPE, stdout=open(self.log, "w"), stderr=subprocess.STDOUT, text=True)
        desktop.programs.append(self)
        self.done = 0
        if not wait_until(lambda: "READY" in read(self.log), 60):
            sys.exit("the program does not start: " + read(self.log)[-500:])

    def tell(self, line, wait=0.5):
        self.process.stdin.write(line + "\n")
        self.process.stdin.flush()
        self.done += 1
        wait_until(lambda: read(self.log).count("DONE") >= self.done)
        time.sleep(wait)

    def lines(self, start):
        return [line for line in read(self.log).splitlines() if line.startswith(start)]

    def signal(self, number):
        """To the guest process itself, which the tag in its arguments finds."""
        for pid in subprocess.run(["pgrep", "-f", self.tag], stdout=subprocess.PIPE, text=True).stdout.split():
            if read("/proc/%s/comm" % pid).startswith("mldr"):
                os.kill(int(pid), number)

    def stop(self):
        self.signal(signal.SIGKILL)
        self.process.kill()
        self.process.wait()


def start_desktop():
    return {"kwin": Kwin, "sway": Sway}[sys.argv[2] if len(sys.argv) > 2 else "kwin"]()


def start_inactive(desktop, path):
    """Two programs: one with a window that has the keyboard, and one that is not active, because the user clicked on that
    window, and shows no window."""
    other = Program(desktop, path)
    other.tell("new 00ff00 titled 0 100 60 900 500")
    other.tell("key 00ff00", 1.5)
    program = Program(desktop, path)
    program.tell("new 808080 titled 0 1020 60 200 200")
    program.tell("key 808080", 1.5)
    desktop.click(250, 400)
    program.tell("hide 808080", 1)
    program.tell("state")
    state = program.lines("STATE")[-1]
    check(state.startswith("STATE active 0 key none"), "the program is not active (%s)" % state[6:])
    return other, program


def expect_place(desktop, window, frame, what):
    """The window, (color, width, height), is on the screen where its frame (y up from the lower edge of the first output)
    says."""
    want = (frame[0], HEIGHT - frame[1] - frame[3])
    wait_until(lambda: desktop.place(*window) == want, 3)
    check(desktop.place(*window) == want, "%s (%s, expected %s)" % (what, desktop.place(*window), want))
