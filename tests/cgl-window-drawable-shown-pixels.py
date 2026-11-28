# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Checks the screenshots of cgl-window-drawable-shown.m: python3 -I cgl-window-drawable-shown-pixels.py <dir with 1.png and 2.png>
# The window is 300x200 points, all red (the GL context's), and has no blue pixel (the CG contents).
import subprocess, sys
from pathlib import Path

directory = Path(sys.argv[1])
errors = []
for stage in (1, 2):
    image = directory / f"{stage}.png"
    data = subprocess.check_output(["magick", str(image), "-depth", "8", "RGB:-"])
    red = blue = 0
    for i in range(0, len(data), 3):
        pixel = data[i:i + 3]
        if pixel == b"\xff\x00\x00":
            red += 1
        elif pixel == b"\x00\x00\xff":
            blue += 1
    print(f"stage {stage}: red {red} pixels, blue {blue} pixels")
    if red != 300 * 200 or blue != 0:
        errors.append(f"stage {stage}: the window shows {red} red and {blue} blue pixels, expected 60000 red and no blue")
print("PASS" if not errors else "FAIL")
for e in errors:
    print(e)
sys.exit(bool(errors))
