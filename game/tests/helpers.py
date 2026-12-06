"""Shared test setup: make src/ and tools/ importable, and build small levels from text."""
import pathlib
import sys

GAME = pathlib.Path(__file__).resolve().parents[1]
for p in (GAME / "src", GAME / "tools"):
    if str(p) not in sys.path:
        sys.path.insert(0, str(p))

from lantern import level  # noqa: E402

CODES = {"#": level.WALL, ".": level.FLOOR, "L": level.LANTERN, "S": level.START, "E": level.EXIT}
SCORING = {"lantern": 100, "step": -1, "finish_bonus": 500}


def make_level(*rows):
    return level.Level(len(rows[0]), len(rows), bytes(CODES[c] for r in rows for c in r))
