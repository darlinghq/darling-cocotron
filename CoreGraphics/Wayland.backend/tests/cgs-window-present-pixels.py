# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Checks the screenshots of cgs-window-present.m: python3 -I cgs-window-present-pixels.py <dir with 1.png..4.png> <output scale>
# The window is 200x100 points whatever the backing size is (the backing has 400x200 pixels), and each of its four
# quadrants is one colour.
import subprocess, sys
from pathlib import Path

directory, scale = Path(sys.argv[1]), float(sys.argv[2])
# stage -> top left, top right, bottom left, bottom right
stages = {
    1: [(255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 0)],
    2: [(0, 0, 0), (255, 128, 0), (255, 0, 255), (0, 255, 255)],
    3: [(0, 0, 0), (255, 128, 0), (255, 0, 255), (0, 255, 255)],
    4: [(128, 0, 0), (0, 128, 0), (0, 0, 128), (128, 128, 128)],
}
errors = []
for stage, colors in stages.items():
    image = directory / f"{stage}.png"
    width, height = map(int, subprocess.check_output(["magick", "identify", "-format", "%w %h", str(image)], text=True).split())
    data = subprocess.check_output(["magick", str(image), "-depth", "8", "RGB:-"])
    boxes = []
    for color in colors:
        pattern = bytes(color)
        xs, ys, count = [], [], 0
        for i in range(0, len(data), 3):
            if data[i:i + 3] == pattern:
                p = i // 3
                xs.append(p % width)
                ys.append(p // width)
                count += 1
        want = round(100 * scale) * round(50 * scale)
        if not xs:
            errors.append(f"stage {stage}: colour {color} is not shown")
            continue
        box = (min(xs), min(ys), max(xs), max(ys))
        boxes.append(box)
        if abs(count - want) > want * 0.02:
            errors.append(f"stage {stage}: colour {color} has {count} pixels, expected {want}")
    if len(boxes) == 4:
        left = min(b[0] for b in boxes)
        top = min(b[1] for b in boxes)
        right = max(b[2] for b in boxes)
        bottom = max(b[3] for b in boxes)
        # The whole window is 200x100 points; the quadrants meet at its centre.
        if abs((right - left + 1) - round(200 * scale)) > 2 or abs((bottom - top + 1) - round(100 * scale)) > 2:
            errors.append(f"stage {stage}: the window is {right - left + 1}x{bottom - top + 1}, expected "
                          f"{round(200 * scale)}x{round(100 * scale)}")
        tl, tr, bl, br = boxes
        if not (tl[2] < tr[0] + 2 and tl[3] < bl[1] + 2 and tr[1] == tl[1] and bl[0] == tl[0]):
            errors.append(f"stage {stage}: the quadrants are not where they should be: {boxes}")
print("PASS" if not errors else "FAIL")
for e in errors:
    print(e)
sys.exit(bool(errors))
