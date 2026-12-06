"""Command line: play a level with a move string.

    python -m lantern.main --level meadow --moves RRDD
"""
import argparse
import json
import pathlib
import sys

from . import game, level

ROOT = pathlib.Path(__file__).resolve().parents[2]


def load_config(root=ROOT):
    with open(root / "config" / "game.json", encoding="utf-8") as fh:
        return json.load(fh)


def load_text(root=ROOT, language="en"):
    with open(root / "config" / "loc" / f"{language}.json", encoding="utf-8") as fh:
        return json.load(fh)


def main(argv=None):
    parser = argparse.ArgumentParser(description="Play a Lantern Keeper level.")
    parser.add_argument("--level", required=True, help="level name from config/game.json")
    parser.add_argument("--moves", required=True, help="moves, e.g. RRDDL (U/D/L/R)")
    parser.add_argument("--root", type=pathlib.Path, default=ROOT, help="game folder (has config/ and assets/)")
    args = parser.parse_args(argv)

    config, text = load_config(args.root), load_text(args.root)
    if args.level not in config["levels"]:
        parser.error(f"unknown level {args.level!r}; choose from {', '.join(config['levels'])}")
    lvl = level.load(args.root / "assets" / "levels" / f"{args.level}.level")
    result = game.play(lvl, args.moves, config["scoring"], config["max_steps"])
    print(text["level_complete"] if result.won else text["level_failed"])
    print(text["score"].format(score=result.score))
    return 0 if result.won else 1


if __name__ == "__main__":
    sys.exit(main())
