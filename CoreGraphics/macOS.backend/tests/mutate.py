#!/usr/bin/env python3
# Copyright (C) 2026 Darling Developers
#
# Licensed under the MIT license, the same as the rest of this project.
# Mutation check of the host tests. usage: mutate.py [name-prefix]
# Every row of mutations.tsv (name, file, search, replace; tab separated; rows of one name are applied together) is
# applied to a copy of the sources, the tests are run against the copy, and the row passes when some test reports a failed
# check (a FAIL line). A signal, a timeout or a build error (an ERROR line) is no result and fails the run, and so does a
# row whose search text is not found.
import os, shutil, subprocess, sys, tempfile

here = os.path.dirname(os.path.abspath(__file__))
src = os.path.dirname(here)
rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(here, "mutations.tsv")) if l.strip() and not l.startswith("#")]
prefix = sys.argv[1] if len(sys.argv) > 1 else ""
bad = 0
groups = {}
for row in rows:
    groups.setdefault(row[0], []).append(row[1:])  # rows of one name are applied together
for name, edits in groups.items():
    if not name.startswith(prefix):
        continue
    with tempfile.TemporaryDirectory() as tmp:
        for f in os.listdir(src):
            if f.endswith((".c", ".h", ".m")):
                shutil.copy(os.path.join(src, f), tmp)
        for extra in ("CGEvent.m", "CGEventObjC.m", "CGEventStream.m"):  # sections of these are compiled by test_nochars.m
            if os.path.exists(os.path.join(os.path.dirname(src), extra)):  # the AppKit half has none
                shutil.copy(os.path.join(os.path.dirname(src), extra), tmp)
        missing = False
        for fname, search, replace in edits:
            search, replace = search.replace("\\n", "\n"), replace.replace("\\n", "\n")
            if replace == "<empty>":  # an empty replacement is written as the marker: a trailing tab does not survive editors
                replace = ""
            path = os.path.join(tmp, fname)
            text = open(path).read()
            if search not in text:
                print(f"ERROR    {name}: search text not found in {fname}")
                missing = True
                break
            open(path, "w").write(text.replace(search, replace, 1))
        if missing:
            bad += 1
            continue
        r = subprocess.run([os.path.join(here, "run.sh")], env=dict(os.environ, SRC=tmp), capture_output=True, text=True)
        # Only a test that ran and reported a failed check (a FAIL line) catches a mutation. An ERROR line (a signal, a
        # timeout, a build error) is no result, and fails the run.
        failed = [l.split()[-1] for l in r.stdout.splitlines() if l.startswith("FAIL")]
        errors = [l for l in r.stdout.splitlines() if l.startswith("ERROR")]
        if errors:
            print(f"ERROR    {name}: {'; '.join(errors)}")
            bad += 1
        elif not failed:
            print(f"SURVIVED {name}")
            bad += 1
        else:
            print(f"killed   {name}  ({', '.join(failed)})")
sys.exit(1 if bad else 0)
