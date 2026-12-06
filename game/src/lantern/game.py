"""Game rules: move the keeper, light lanterns, reach the exit. Deterministic, no I/O."""
from .level import WALL

MOVES = {"U": (0, -1), "D": (0, 1), "L": (-1, 0), "R": (1, 0)}


class Result:
    def __init__(self, won, score, steps, lit, position, blocked):
        self.won, self.score, self.steps, self.lit = won, score, steps, lit
        self.position, self.blocked = position, blocked

    def __repr__(self):
        return (f"Result(won={self.won}, score={self.score}, steps={self.steps}, "
                f"lit={self.lit}, position={self.position}, blocked={self.blocked})")


def play(level, moves, scoring, max_steps):
    """Plays a move string such as "RRDDL" on a level and returns the Result.

    A move into a wall costs a step but doesn't move. You win by standing on the exit
    after every lantern is lit; the game stops at that moment or after max_steps.
    """
    x, y = level.start
    remaining = level.lanterns()
    lit, steps, blocked, score = 0, 0, 0, 0
    for move in moves.upper():
        if move not in MOVES:
            raise ValueError(f"unknown move {move!r}; use U, D, L or R")
        if steps >= max_steps:
            break
        steps += 1
        score += scoring["step"]
        dx, dy = MOVES[move]
        if level.tile(x + dx, y + dy) == WALL:
            blocked += 1
            continue
        x, y = x + dx, y + dy
        if (x, y) in remaining:
            remaining.discard((x, y))
            lit += 1
            score += scoring["lantern"]
        if not remaining and (x, y) == level.exit:
            score += scoring["finish_bonus"]
            return Result(True, score, steps, lit, (x, y), blocked)
    return Result(False, score, steps, lit, (x, y), blocked)
