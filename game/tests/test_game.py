"""Rules of the game, on small hand-made levels."""
import unittest

from helpers import SCORING, make_level
from lantern import game, level, solver


class Play(unittest.TestCase):
    def setUp(self):
        self.lvl = make_level("#####", "#SLE#", "#####")

    def test_lighting_every_lantern_then_reaching_the_exit_wins(self):
        r = game.play(self.lvl, "RR", SCORING, 10)
        self.assertTrue(r.won)
        self.assertEqual(r.score, 100 + 500 - 2)

    def test_reaching_the_exit_with_a_lantern_unlit_does_not_win(self):
        lvl = make_level("######", "#S.E.#", "#..L.#", "######")
        r = game.play(lvl, "RR", SCORING, 10)
        self.assertFalse(r.won)

    def test_walls_block_and_still_cost_a_step(self):
        r = game.play(self.lvl, "UR", SCORING, 10)
        self.assertEqual((r.blocked, r.steps, r.position), (1, 2, (2, 1)))

    def test_max_steps_ends_the_game(self):
        r = game.play(self.lvl, "LLLLRR", SCORING, 4)
        self.assertFalse(r.won)
        self.assertEqual(r.steps, 4)

    def test_bad_moves_are_rejected(self):
        with self.assertRaises(ValueError):
            game.play(self.lvl, "RX", SCORING, 10)


class Solver(unittest.TestCase):
    def test_finds_the_shortest_route(self):
        lvl = make_level("#######", "#L.S.E#", "#######")
        self.assertEqual(solver.solve(lvl, 50), "LLRRRR")

    def test_reports_an_unwinnable_level(self):
        lvl = make_level("#####", "#S#E#", "#####")
        self.assertIsNone(solver.solve(lvl, 50))


class LevelFormat(unittest.TestCase):
    def test_round_trip(self):
        lvl = make_level("#####", "#SLE#", "#####")
        again = level.parse(lvl.to_bytes(total_size=200, padding=bytes(200)))
        self.assertEqual((again.width, again.height, again.grid), (lvl.width, lvl.height, lvl.grid))

    def test_rejects_garbage(self):
        for data in (b"", b"PNG\x00" + bytes(20), level.HEADER.pack(b"LKLV", 2, 1, 1, 0) + b"\x00"):
            with self.assertRaises(level.LevelError):
                level.parse(data)

    def test_needs_one_start_and_one_exit(self):
        with self.assertRaises(level.LevelError):
            make_level("#####", "#S.S#", "#####")


class GameText(unittest.TestCase):
    def test_localized_text_loads_and_has_no_byte_order_mark(self):
        # JSON forbids a BOM and json.load rejects one. Perforce's utf8 file type would add
        # one on sync, which is why the typemap stores config/loc/ as plain text.
        from lantern import main
        from helpers import GAME
        raw = (GAME / "config" / "loc" / "en.json").read_bytes()
        self.assertFalse(raw.startswith(b"\xef\xbb\xbf"), "en.json starts with a byte-order mark")
        self.assertIn("{score}", main.load_text(GAME)["score"])


if __name__ == "__main__":
    unittest.main()
