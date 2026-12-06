"""The build script's packaging and provenance (tools/build.py)."""
import io
import unittest
import zipfile

from helpers import GAME  # noqa: F401  (puts tools/ on the import path)

import build  # noqa: E402


class Package(unittest.TestCase):
    files = {"src/a.py": b"print(1)\n", "assets/x.bin": bytes(range(256)), "config/c.json": b"{}"}
    version = {"project": "p", "version": "1", "changelist": "42", "stream": "//game/main", "build_number": "7"}

    def test_same_inputs_give_identical_bytes(self):
        self.assertEqual(build.make_package(self.files, self.version), build.make_package(dict(reversed(self.files.items())), self.version))

    def test_entries_are_sorted_with_fixed_dates_and_include_version_json(self):
        with zipfile.ZipFile(io.BytesIO(build.make_package(self.files, self.version))) as zf:
            names = zf.namelist()
            self.assertEqual(names, sorted(names))
            self.assertIn("version.json", names)
            self.assertTrue(all(i.date_time == build.FIXED_TIME for i in zf.infolist()))
            self.assertIn(b'"changelist": "42"', zf.read("version.json"))

    def test_inputs_hash_ignores_build_number_but_not_content(self):
        h = build.inputs_hash(self.files)
        self.assertEqual(h, build.inputs_hash(dict(self.files)))
        changed = dict(self.files, **{"src/a.py": b"print(2)\n"})
        self.assertNotEqual(h, build.inputs_hash(changed))


if __name__ == "__main__":
    unittest.main()
