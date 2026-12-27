#!/usr/bin/env python3
# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Mutation check of the host tests. usage: mutate.py [name-prefix]
# Every row of mutations.tsv (name, file, search, replace; tab separated) is applied to a copy of the sources, the
# tests are run against the copy, and the row passes when some test fails. A row whose search text is not found fails.
import os, shutil, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))
src = os.path.dirname(here)
rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(here, "mutations.tsv")) if l.strip() and not l.startswith("#")]
prefix = sys.argv[1] if len(sys.argv) > 1 else ""
bad = 0
for name, fname, search, replace in rows:
    search, replace = search.replace("\\n", "\n"), replace.replace("\\n", "\n")
    if not name.startswith(prefix):
        continue
    with tempfile.TemporaryDirectory() as tmp:
        for f in os.listdir(src):
            if f.endswith((".c", ".h")):
                shutil.copy(os.path.join(src, f), tmp)
        path = os.path.join(tmp, fname)
        text = open(path).read()
        if search not in text:
            print(f"ERROR    {name}: search text not found in {fname}")
            bad += 1
            continue
        open(path, "w").write(text.replace(search, replace, 1))
        r = subprocess.run([os.path.join(here, "run.sh")], env=dict(os.environ, SRC=tmp), capture_output=True, text=True)
        failed = [l.split()[-1] for l in r.stdout.splitlines() if l.startswith("FAIL")]
        if r.returncode == 0:
            print(f"SURVIVED {name}")
            bad += 1
        else:
            print(f"killed   {name}  ({', '.join(failed) or 'run error'})")
sys.exit(1 if bad else 0)
