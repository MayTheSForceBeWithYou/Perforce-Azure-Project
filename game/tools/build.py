#!/usr/bin/env python3
"""Builds Lantern Keeper: compile -> check assets -> test -> package -> build-info.json.

    python tools/build.py --changelist 42 --build-number 7 --stream //game/main
    python tools/build.py --generate-assets          # local run without Perforce

Outputs in --out (default: out/ next to tools/):
    lantern-keeper-<version>-b<build>-cl<changelist>.zip   the package
    build-info.json                                         what was built, from what, where, result

Reproducible: the package holds sources, config, assets and version.json, stored
uncompressed with fixed timestamps in sorted order. The same changelist and build number
give the same bytes on any agent, Linux or Windows. inputs_sha256 in build-info.json
doesn't depend on the build number at all: two builds of one changelist share it.

build-info.json is written even when a step fails (result FAILURE, failed_step), so the
pipeline can always publish what happened. Exit code 0 = success, 1 = failure.
"""
import argparse
import datetime
import hashlib
import io
import json
import os
import pathlib
import platform
import py_compile
import socket
import sys
import tempfile
import time
import unittest
import zipfile

GAME = pathlib.Path(__file__).resolve().parents[1]
PACKAGED = ("src", "config", "assets", "docs")   # folders that go into the package
FIXED_TIME = (1980, 1, 1, 0, 0, 0)                 # zip's earliest date: no build time in the bytes


class StepFailed(Exception):
    def __init__(self, step, message):
        super().__init__(message)
        self.step = step


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def package_inputs(root):
    """{relative path: bytes} for everything that goes into the package, minus caches."""
    files = {}
    for top in PACKAGED:
        for path in sorted((root / top).rglob("*")):
            if path.is_file() and "__pycache__" not in path.parts and path.suffix != ".pyc":
                files[path.relative_to(root).as_posix()] = path.read_bytes()
    return files


def inputs_hash(files):
    """One hash over every input file's path and content: equal inputs, equal hash."""
    h = hashlib.sha256()
    for path in sorted(files):
        h.update(path.encode() + b"\0" + sha256(files[path]).encode() + b"\n")
    return h.hexdigest()


def step_compile(root):
    """Byte-compiles every source file into a throwaway folder: a syntax error fails here."""
    with tempfile.TemporaryDirectory() as tmp:
        for src in sorted((root / "src").rglob("*.py")):
            try:
                py_compile.compile(str(src), cfile=os.path.join(tmp, "x.pyc"), doraise=True)
            except py_compile.PyCompileError as exc:
                raise StepFailed("compile", str(exc)) from None


def step_test(root):
    """Runs tests/ in this process. Returns counts; raises if anything failed."""
    tests = root / "tests"
    for p in (str(tests), str(root / "src"), str(root / "tools")):
        if p not in sys.path:
            sys.path.insert(0, p)
    suite = unittest.TestLoader().discover(str(tests), top_level_dir=str(tests))
    result = unittest.TextTestRunner(stream=sys.stdout, verbosity=1).run(suite)
    counts = {"run": result.testsRun, "failures": len(result.failures), "errors": len(result.errors), "skipped": len(result.skipped)}
    if not result.wasSuccessful():
        raise StepFailed("test", f"{counts['failures']} failure(s), {counts['errors']} error(s)")
    return counts


def step_assets(root, generate):
    sys.path.insert(0, str(root / "tools"))
    import gen_assets
    if generate:
        gen_assets.main(["--out", str(root / "assets")])
    manifest = json.loads(gen_assets.MANIFEST.read_text(encoding="utf-8"))
    for path, expected in manifest.items():
        f = root / "assets" / path
        if not f.exists():
            raise StepFailed("assets", f"missing asset {path} (sync it from Perforce, or use --generate-assets)")
        if gen_assets.manifest_of({path: f.read_bytes()})[path] != expected:
            raise StepFailed("assets", f"{path} doesn't match tools/asset-manifest.json")


def make_package(files, version_info):
    """Deterministic zip: sorted entries, stored, fixed dates and permissions."""
    buf = io.BytesIO()
    entries = dict(files)
    entries["version.json"] = (json.dumps(version_info, indent=2, sort_keys=True) + "\n").encode()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_STORED) as zf:
        for path in sorted(entries):
            info = zipfile.ZipInfo(path, FIXED_TIME)
            info.external_attr = 0o644 << 16
            info.create_system = 3   # always "Unix", whatever OS builds it
            zf.writestr(info, entries[path])
    return buf.getvalue()


def main(argv=None):
    parser = argparse.ArgumentParser(description="Build Lantern Keeper.")
    parser.add_argument("--changelist", default=os.environ.get("P4_CHANGELIST", "local"),
                        help="changelist being built (default: $P4_CHANGELIST or 'local')")
    parser.add_argument("--build-number", default=os.environ.get("BUILD_NUMBER", "0"))
    parser.add_argument("--stream", default=os.environ.get("P4_STREAM", "local"))
    parser.add_argument("--agent", default=os.environ.get("NODE_NAME") or socket.gethostname())
    parser.add_argument("--root", type=pathlib.Path, default=GAME)
    parser.add_argument("--out", type=pathlib.Path, default=GAME / "out")
    parser.add_argument("--generate-assets", action="store_true", help="generate assets/ first (local runs)")
    args = parser.parse_args(argv)

    root, started = args.root.resolve(), time.monotonic()
    config = json.loads((root / "config" / "game.json").read_text(encoding="utf-8"))
    info = {
        "project": "lantern-keeper",
        "version": config["version"],
        "changelist": args.changelist,
        "stream": args.stream,
        "build_number": args.build_number,
        "timestamp_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "agent": args.agent,
        "os": f"{platform.system()} {platform.release()}",
        "python": platform.python_version(),
        "result": "FAILURE",
        "failed_step": None,
        "message": "",
    }
    args.out.mkdir(parents=True, exist_ok=True)
    try:
        print("==> compile"); step_compile(root)
        print("==> assets"); step_assets(root, args.generate_assets)
        print("==> test"); info["tests"] = step_test(root)
        print("==> package")
        files = package_inputs(root)
        version_info = {k: info[k] for k in ("project", "version", "changelist", "stream", "build_number")}
        package = make_package(files, version_info)
        name = f"lantern-keeper-{config['version']}-b{args.build_number}-cl{args.changelist}.zip"
        (args.out / name).write_bytes(package)
        info.update(result="SUCCESS", package=name, package_sha256=sha256(package),
                    package_bytes=len(package), inputs_sha256=inputs_hash(files), files=len(files))
    except StepFailed as exc:
        info.update(failed_step=exc.step, message=str(exc))
        print(f"BUILD FAILED in {exc.step}: {exc}", file=sys.stderr)
    info["duration_seconds"] = round(time.monotonic() - started, 2)
    (args.out / "build-info.json").write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
    print(f"==> {info['result']}: changelist {info['changelist']}, build {info['build_number']} -> {args.out / 'build-info.json'}")
    return 0 if info["result"] == "SUCCESS" else 1


if __name__ == "__main__":
    sys.exit(main())
