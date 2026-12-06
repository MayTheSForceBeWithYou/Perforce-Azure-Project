"""The shipped assets: deterministic, well-formed, and every level winnable.

Assets aren't stored in Git: tools/gen_assets.py generates them, and these tests regenerate
them in memory. In Perforce they're real submitted files; test_synced_assets_match then
checks the synced copies against the same manifest.
"""
import io
import json
import struct
import unittest
import wave
import zlib

from helpers import GAME  # sets up the import path first

import gen_assets  # noqa: E402
from lantern import level, solver  # noqa: E402


class Assets(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.assets = gen_assets.generate()
        cls.manifest = json.loads(gen_assets.MANIFEST.read_text(encoding="utf-8"))
        cls.config = json.loads((GAME / "config" / "game.json").read_text(encoding="utf-8"))

    def test_generation_matches_the_manifest(self):
        self.assertEqual(gen_assets.manifest_of(self.assets), self.manifest)

    def test_synced_assets_match_the_manifest(self):
        folder = GAME / "assets"
        if not folder.exists():
            self.skipTest("no assets/ folder (run tools/gen_assets.py, or sync from Perforce)")
        for path, expected in self.manifest.items():
            data = (folder / path).read_bytes()
            self.assertEqual(gen_assets.manifest_of({path: data})[path], expected, path)

    def test_pngs_are_valid(self):
        for path in (p for p in self.assets if p.endswith(".png")):
            data = self.assets[path]
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n", path)
            width, height = struct.unpack(">II", data[16:24])
            idat_len = struct.unpack(">I", data[33:37])[0]
            raw = zlib.decompress(data[41:41 + idat_len])
            self.assertEqual(len(raw), height * (1 + 4 * width), path)

    def test_wavs_are_valid(self):
        for path in (p for p in self.assets if p.endswith(".wav")):
            with wave.open(io.BytesIO(self.assets[path])) as w:
                self.assertEqual((w.getnchannels(), w.getsampwidth()), (1, 2), path)
                self.assertGreater(w.getnframes(), 0, path)

    def test_every_configured_level_exists_is_big_and_is_winnable(self):
        for name in self.config["levels"]:
            data = self.assets[f"levels/{name}.level"]
            self.assertGreaterEqual(len(data), 1024 * 1024, name)
            moves = solver.solve(level.parse(data), self.config["max_steps"])
            self.assertIsNotNone(moves, f"{name} can't be won within max_steps")


if __name__ == "__main__":
    unittest.main()
