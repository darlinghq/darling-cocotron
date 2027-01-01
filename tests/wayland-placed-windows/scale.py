#!/usr/bin/env python3
# Copyright (C) 2026 Darling contributors
#
# The scale of windows on two outputs, one with scale 1 and one with scale 2. Until its surface is on an output, a window has
# the scale of the screen its frame is on, so that what is drawn before it appears has the right number of pixels. It learns of
# another scale once, when the compositor shows it on another output.
#
#   scale.py GUEST_PROGRAM [kwin|sway]
#
# GUEST_PROGRAM is scale.m built for the guest; see appkit.py for what else is needed.
import re
import sys

from desktop import WIDTH, Program, check, finish, read, start_desktop


def main():
    desktop = start_desktop()
    try:
        program = Program(desktop, sys.argv[1])
        scales = {float(x): int(s) for x, s in (line.split()[1:] for line in program.lines("SCREEN"))}
        check(sorted(scales) == [0, WIDTH] and sorted(scales.values()) == [1, 2], "two screens with scale 1 and 2 (%s)" % scales)

        def tell(line, name):
            log = len(read(program.log))
            program.tell(line, 0)
            text = read(program.log)[log:]
            found = []
            for tag in "BEFORE", "WINDOW":
                words = re.search("^%s %s (.*)" % (tag, name), text, re.M).group(1).split()
                found.append({k: float(v) for k, v in zip(words[::2], words[1::2])})
            buffers = [tuple(map(int, b)) for b in re.findall(r"(?:create_buffer\(new id wl_buffer[@#]\d+, 0|zwp_linux_buffer_params_v1[@#]\d+\.create(?:_immed)?\("
                                                     r"(?:new id wl_buffer[@#]\d+, )?)(?:, )?(\d+), (\d+),", text)]
            return found[0], found[1], buffers

        def answers(state, scale, what):
            got = [state[k] for k in ("scale", "pixels", "screen")]
            check(got == [scale] * 3, "%s: the window, its view and its screen say %d (%s)" % (what, scale, got))

        sizes = iter(range(200, 300, 10))
        for x in 0, WIDTH:
            scale, other_x = scales[x], WIDTH - x
            other = scales[other_x]
            for kind in "panel", "titled":
                name, width = "%s%d" % (kind, x), next(sizes)
                what = "a %s window for the output with scale %d" % (kind, scale)
                before, after, _ = tell("new %s %s %d 300 %d 61" % (name, kind, x + 100, width), name)
                answers(before, scale, what + ", just filled")
                answers(after, scale, what + ", 1.5 s later")
                before, after, _ = tell("move %s %d 300" % (name, other_x + 100), name)
                answers(before, other, what + ", moved to the other screen while hidden")
                check(after["notes"] == after["changes"] == 1, "one notification for it (%d, %d)" % (after["notes"], after["changes"]))
                before, after, _ = tell("move %s %d 300" % (name, x + 100), name)
                answers(before, scale, what + ", moved back")
                if kind == "titled":
                    continue  # where the compositor puts it is its own choice
                before, after, buffers = tell("show " + name, name)
                answers(before, scale, what + ", ordered in")
                answers(after, scale, what + ", shown")
                check(after["notes"] == 2, "no notification for being shown (%d more)" % (after["notes"] - 2))
                check(after["drawn"] == scale, "it is drawn with %d pixels per point (%g)" % (scale, after["drawn"]))
                wrong = [b for b in buffers if b == (width * other, 61 * other)]
                check((width * scale, 61 * scale) in buffers and not wrong, "its buffers have the scale from the first on (%s)" % buffers)
                _, after, _ = tell("move %s %d 300" % (name, other_x + 100), name)
                answers(after, other, what + ", moved to the other output while shown")
                check(after["notes"] == 3 and after["drawn"] == other, "one notification, drawn again (%d, %g)" %
                      (after["notes"] - 2, after["drawn"]))
                tell("hide " + name, name)
                tell("move %s %d 300" % (name, x + 100), name)
                _, after, _ = tell("show " + name, name)
                answers(after, scale, what + ", hidden, moved back and shown again")
                check(after["notes"] == 4 and after["drawn"] == scale, "one notification, drawn again (%d, %g)" %
                      (after["notes"] - 3, after["drawn"]))
                tell("hide " + name, name)
        # Shown where the compositor wants: the scale is the one of that output, after one change at most.
        for x in 0, WIDTH:
            name = "titled%d" % x
            _, after, _ = tell("show " + name, name)
            check(after["scale"] in (1, 2) and after["drawn"] == after["scale"] and
                  after["notes"] == 2 + (after["scale"] != scales[x]), "a titled window is shown with the scale of its output (%s)" % after)
    finally:
        desktop.close()
    return finish()


if __name__ == "__main__":
    sys.exit(main())
