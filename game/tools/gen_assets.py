#!/usr/bin/env python3
"""Generates the game's binary assets: art (PNG), audio (WAV) and levels (.level).

The output is byte-for-byte identical on every machine and Python version, so the same
asset always has the same hash. That's what lets the tests check them against
tools/asset-manifest.json and lets you prove which bytes went into a build:
  - PNG data uses uncompressed ("stored") deflate blocks, so no zlib version can change it
  - audio uses integer-only waveforms (no floating point sin, which can differ by a bit)
  - level padding comes from Python's Mersenne Twister with a fixed seed

    python tools/gen_assets.py                 # writes assets/ next to tools/
    python tools/gen_assets.py --out /tmp/a    # somewhere else
    python tools/gen_assets.py --check         # regenerate in memory, compare with the manifest
    python tools/gen_assets.py --write-manifest
"""
import argparse
import hashlib
import json
import pathlib
import random
import struct
import sys
import wave
import zlib

GAME = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(GAME / "src"))
from lantern import level as lvl  # noqa: E402

MANIFEST = GAME / "tools" / "asset-manifest.json"
TILE_CODES = {"#": lvl.WALL, ".": lvl.FLOOR, "L": lvl.LANTERN, "S": lvl.START, "E": lvl.EXIT}
PALETTE = {  # RGBA per tile type
    lvl.FLOOR: (58, 74, 46, 255), lvl.WALL: (40, 38, 52, 255), lvl.LANTERN: (247, 196, 72, 255),
    lvl.START: (90, 140, 210, 255), lvl.EXIT: (200, 90, 80, 255),
}


# ---- PNG ---------------------------------------------------------------------------------

def _stored_deflate(raw):
    """A zlib stream made of stored (uncompressed) blocks: deterministic everywhere."""
    out = bytearray(b"\x78\x01")
    for i in range(0, len(raw), 65535):
        block = raw[i:i + 65535]
        final = 1 if i + 65535 >= len(raw) else 0
        out += struct.pack("<BHH", final, len(block), 0xFFFF ^ len(block)) + block
    if not raw:
        out += struct.pack("<BHH", 1, 0, 0xFFFF)
    out += struct.pack(">I", zlib.adler32(raw))
    return bytes(out)


def png(width, height, pixel):
    """pixel(x, y) -> (r, g, b, a). Returns PNG bytes."""
    rows = bytearray()
    for y in range(height):
        rows.append(0)  # filter: none
        for x in range(width):
            rows += bytes(pixel(x, y))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", _stored_deflate(bytes(rows))) + chunk(b"IEND", b"")


def tiles_png():
    """A 5-tile sprite sheet, 32x32 per tile, with a 1-pixel darker border."""
    size = 32

    def pixel(x, y):
        tile = x // size
        r, g, b, a = PALETTE[tile]
        lx, ly = x % size, y % size
        if lx in (0, size - 1) or ly in (0, size - 1):
            return (r * 3 // 4, g * 3 // 4, b * 3 // 4, a)
        return (r, g, b, a)
    return png(size * len(PALETTE), size, pixel)


def title_png():
    """512x256 night-sky gradient with a lantern glow, integer math only."""
    w, h = 512, 256
    cx, cy, radius2 = 256, 150, 60 * 60

    def pixel(x, y):
        d2 = (x - cx) ** 2 + (y - cy) ** 2
        glow = max(0, radius2 - d2) * 200 // radius2
        return (min(255, 10 + y // 8 + glow), min(255, 12 + y // 6 + glow * 3 // 4), min(255, 40 + y // 4 + glow // 4), 255)
    return png(w, h, pixel)


# ---- WAV ---------------------------------------------------------------------------------

def wav(samples, rate=22050):
    import io
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(b"".join(struct.pack("<h", s) for s in samples))
    return buf.getvalue()


def triangle(period, amplitude, i):
    phase = i % period
    half = period // 2
    v = phase if phase < half else period - phase      # 0 .. half
    return (4 * amplitude * v) // period - amplitude      # -amplitude .. +amplitude


def tone(period, seconds, amplitude=8000, rate=22050):
    n = int(seconds * rate)
    fade = max(1, n // 10)
    return [triangle(period, amplitude, i) * min(i, n - i, fade) // fade for i in range(n)]


def theme():
    """Ten seconds: a repeating four-note figure. Periods are samples per cycle."""
    notes = [84, 75, 67, 56]  # about 262, 294, 329, 394 Hz at 22050 Hz
    out = []
    for bar in range(10):
        for n in notes:
            out += tone(n if bar % 2 == 0 else n * 2, 0.25, 5000)
    return out


# ---- Levels ------------------------------------------------------------------------------

def level_bytes(name, source):
    rows = source["map"]
    width, height = len(rows[0]), len(rows)
    if any(len(r) != width for r in rows):
        raise ValueError(f"{name}: rows have different lengths")
    grid = bytes(TILE_CODES[c] for row in rows for c in row)
    level = lvl.Level(width, height, grid, source["seed"])
    size = source["size_mb"] * 1024 * 1024
    padding = random.Random(source["seed"]).randbytes(size)
    return level.to_bytes(total_size=size, padding=padding)


# ---- Driver ------------------------------------------------------------------------------

def generate():
    """Returns {relative path: bytes} for every asset."""
    sources = json.loads((GAME / "tools" / "level_sources.json").read_text(encoding="utf-8"))
    assets = {
        "art/tiles.png": tiles_png(),
        "art/title.png": title_png(),
        "audio/step.wav": wav(tone(110, 0.08)),
        "audio/lantern.wav": wav(tone(50, 0.4) + tone(42, 0.4)),
        "audio/theme.wav": wav(theme()),
    }
    for name, source in sources.items():
        if not name.startswith("_"):
            assets[f"levels/{name}.level"] = level_bytes(name, source)
    return assets


def manifest_of(assets):
    return {path: {"sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data)} for path, data in sorted(assets.items())}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=pathlib.Path, default=GAME / "assets")
    parser.add_argument("--check", action="store_true", help="compare with the manifest; write nothing")
    parser.add_argument("--write-manifest", action="store_true", help="update tools/asset-manifest.json")
    args = parser.parse_args(argv)

    assets = generate()
    manifest = manifest_of(assets)
    if args.check:
        expected = json.loads(MANIFEST.read_text(encoding="utf-8"))
        if manifest != expected:
            for path in sorted(set(manifest) | set(expected)):
                if manifest.get(path) != expected.get(path):
                    print(f"MISMATCH {path}: generated {manifest.get(path)}, manifest {expected.get(path)}")
            return 1
        print(f"{len(manifest)} assets match the manifest.")
        return 0
    if args.write_manifest:
        MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n")
        print(f"Wrote {MANIFEST}")
        return 0
    for path, data in assets.items():
        target = args.out / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    print(f"Wrote {len(assets)} assets ({sum(map(len, assets.values())) // 1024} KiB) to {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
