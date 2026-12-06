"""Unit tests for the change-submit trigger's rules (config/p4/triggers/check-submit.py).

    python -m unittest discover -s tests -p "test_*.py"
"""
import importlib.util
import pathlib
import unittest

_path = pathlib.Path(__file__).resolve().parent.parent / "config" / "p4" / "triggers" / "check-submit.py"
_spec = importlib.util.spec_from_file_location("check_submit", _path)
check_submit = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(check_submit)


def lister(tree):
    """A fake depot: {"//game/main": ["Art", "README.md"], ...}."""
    return lambda d: tree.get(d, [])


class FindProblems(unittest.TestCase):
    def check(self, files, desc="Add hero sprite", tree=None):
        return check_submit.find_problems(desc, files, lister(tree or {}))

    def test_clean_change_passes(self):
        self.assertEqual(self.check([("//game/main/art/hero.png", "add")], tree={"//game/main": ["art"]}), [])

    def test_empty_or_placeholder_description_is_rejected(self):
        for desc in ("", "   ", "<enter description here>"):
            self.assertTrue(self.check([("//game/main/a.txt", "edit")], desc=desc), desc)

    def test_junk_files_are_rejected(self):
        for name in ("game.exe", "build.log", "Thumbs.db", ".DS_Store", "x.PYC"):
            problems = self.check([(f"//game/main/{name}", "add")])
            self.assertTrue(problems, name)

    def test_case_collision_with_existing_folder(self):
        problems = self.check([("//game/main/Art/hero.png", "add")], tree={"//game/main": ["art"]})
        self.assertEqual(len(problems), 1)
        self.assertIn("'Art' differs only by case from existing '//game/main/art'", problems[0])

    def test_case_collision_with_existing_file(self):
        problems = self.check([("//game/main/art/Hero.png", "add")],
                              tree={"//game/main": ["art"], "//game/main/art": ["hero.png"]})
        self.assertEqual(len(problems), 1)

    def test_case_collision_inside_one_changelist(self):
        problems = self.check([("//game/main/a/x.png", "add"), ("//game/main/A/x.png", "add")])
        self.assertTrue(any("same changelist" in p for p in problems))

    def test_edits_of_existing_files_are_not_case_checked(self):
        # Only new paths can create a collision; editing an existing file can't.
        self.assertEqual(self.check([("//game/main/Art/hero.png", "edit")], tree={"//game/main": ["art"]}), [])

    def test_stream_root_itself_is_not_compared(self):
        # //game/Main vs //game/main is the stream name, decided by the stream spec, not by files.
        self.assertEqual(self.check([("//game/main/x.png", "add")], tree={"//game": ["Main"]}), [])


if __name__ == "__main__":
    unittest.main()
