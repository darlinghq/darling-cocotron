# Copyright (C) 2026 Lubos Dolezel
#
# Licensed under the MIT license, the same as the rest of this project.
# Checks the screenshots of nsopenglcontext-surface-opacity.m:
#   python3 -I nsopenglcontext-surface-opacity-pixels.py <dir with 1.png, 2.png and 3.png>
# The window is 300x200 points. At stages 1 and 3 (opaque) it is all red; at stage 2 (opacity 0) no pixel is plain red,
# as the red with alpha 0 is blended with the blue window below it.
import subprocess, sys
from pathlib import Path

directory = Path(sys.argv[1])
errors = []
for stage in (1, 2, 3):
    data = subprocess.check_output(["magick", str(directory / f"{stage}.png"), "-depth", "8", "RGB:-"])
    red = sum(1 for i in range(0, len(data), 3) if data[i:i + 3] == b"\xff\x00\x00")
    print(f"stage {stage}: {red} red pixels")
    if stage != 2 and red != 300 * 200:
        errors.append(f"stage {stage}: {red} red pixels, expected 60000 (an opaque surface shows its pixels as they are)")
    if stage == 2 and red != 0:
        errors.append(f"stage 2: {red} red pixels, expected none (a surface with opacity 0 is blended)")
print("PASS" if not errors else "FAIL")
for e in errors:
    print(e)
sys.exit(bool(errors))
