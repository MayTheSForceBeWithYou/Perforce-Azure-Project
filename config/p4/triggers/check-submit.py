#!/usr/bin/env python3
"""change-submit trigger: rejects a submit that breaks the depot's house rules.

Rules
  1. The description says something (not empty, not the form's placeholder text).
  2. No junk files: build output, editor and OS litter (see BLOCKED_*).
  3. No case-only collisions. The server is case-sensitive (Linux), but Windows and macOS
     workspaces aren't: //game/main/Art/hero.png and //game/main/art/hero.png would be two
     files on the server and one file on an artist's PC. Any new path that differs from an
     existing path (or another new path) only by case is rejected.

The trigger table (specs/triggers.txt) runs it as:  python3 check-submit.py %change%
It runs on the P4 VM as the perforce account, using the super user's ticket in
/p4/.p4tickets. Exit 0 accepts the submit; exit 1 rejects it and shows the printed text to
the person submitting.

The rules are plain functions (find_problems) so tests/test_check_submit.py can test them
without a server.
"""
import io
import marshal
import os
import posixpath
import subprocess
import sys

BLOCKED_EXTENSIONS = {".exe", ".obj", ".o", ".pdb", ".pyc", ".tmp", ".log", ".bak", ".swp"}
BLOCKED_NAMES = {"thumbs.db", ".ds_store", "desktop.ini"}
PLACEHOLDER = "<enter description here>"
ADD_ACTIONS = {"add", "branch", "move/add", "import"}


def find_problems(description, files, list_dir):
    """Returns a list of human-readable problems; empty means the submit is fine.

    description: the changelist description
    files:       list of (depot_path, action) in the changelist
    list_dir:    function(depot_dir) -> iterable of names (files and subfolders) that already
                 exist directly inside depot_dir, e.g. "//game/main/art" -> ["hero.png", "ui"]
    """
    problems = []
    text = (description or "").strip()
    if not text or text.lower() == PLACEHOLDER:
        problems.append("Describe the change: the description is empty.")

    for path, _action in files:
        name = posixpath.basename(path)
        ext = posixpath.splitext(name)[1].lower()
        if name.lower() in BLOCKED_NAMES or ext in BLOCKED_EXTENSIONS:
            problems.append(f"{path}: {name} is build output or OS/editor litter; don't submit it.")

    new_paths = [p for p, a in files if a in ADD_ACTIONS]
    seen = {}
    for path in new_paths:
        key = path.lower()
        if key in seen and seen[key] != path:
            problems.append(f"{path}: differs only by case from {seen[key]} in the same changelist.")
        seen.setdefault(key, path)

    cache = {}
    for path in new_paths:
        # Check every level below the stream root: a folder can collide too (Art/ vs art/).
        parts = path[2:].split("/")              # "//game/main/a/b.png" -> ["game","main","a","b.png"]
        for depth in range(2, len(parts)):
            parent = "//" + "/".join(parts[:depth])
            component = parts[depth]
            if parent not in cache:
                cache[parent] = list(list_dir(parent))
            for existing in cache[parent]:
                if existing != component and existing.lower() == component.lower():
                    problems.append(f"{path}: '{component}' differs only by case from existing "
                                    f"'{parent}/{existing}'. Use the existing spelling.")
    return problems


# ---- Talking to the server ----------------------------------------------------------------

def read_env(path="/etc/perforce/p4lab.env"):
    env = {}
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, value = line.split("=", 1)
                env[key] = value
    return env


def p4(*args):
    """Runs p4 -G (Python marshal output) and returns the records."""
    proc = subprocess.run(["p4", "-G", *args], capture_output=True, check=False)
    records = []
    stream = io.BytesIO(proc.stdout)
    while True:
        try:
            rec = marshal.load(stream)
        except EOFError:
            break
        records.append({k.decode(): (v.decode("utf-8", "replace") if isinstance(v, bytes) else v)
                        for k, v in rec.items()})
    errors = [r.get("data", "") for r in records if r.get("code") == "error"]
    if proc.returncode != 0 and not records:
        raise RuntimeError(proc.stderr.decode("utf-8", "replace").strip() or f"p4 {args[0]} failed")
    return [r for r in records if r.get("code") != "error"], errors


def list_dir(depot_dir):
    names = []
    dirs, _ = p4("dirs", f"{depot_dir}/*")
    names += [posixpath.basename(d["dir"]) for d in dirs if "dir" in d]
    files, _ = p4("files", "-e", f"{depot_dir}/*")
    names += [posixpath.basename(f["depotFile"]) for f in files if "depotFile" in f]
    return names


def main(argv):
    if len(argv) != 2 or not argv[1].isdigit():
        print("usage: check-submit.py <changelist>")
        return 1
    env = read_env()
    os.environ.update({
        "P4PORT": "ssl:localhost:" + env.get("P4PORT", "ssl:1666").rsplit(":", 1)[-1],
        "P4USER": env.get("P4_SUPER_USER", "p4admin"),
        "P4TICKETS": "/p4/.p4tickets",
        "P4TRUST": "/p4/.p4trust",
    })
    change = argv[1]
    described, errors = p4("describe", "-s", change)
    if errors or not described:
        print(f"check-submit: couldn't read changelist {change}: {' '.join(errors)}")
        return 1
    rec = described[0]
    files, i = [], 0
    while f"depotFile{i}" in rec:
        files.append((rec[f"depotFile{i}"], rec.get(f"action{i}", "")))
        i += 1
    problems = find_problems(rec.get("desc", ""), files, list_dir)
    if problems:
        print(f"Changelist {change} rejected by check-submit:")
        for p in problems:
            print("  - " + p)
        return 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Exception as exc:  # a broken trigger must say why, not just fail
        print(f"check-submit failed: {exc}")
        sys.exit(1)
