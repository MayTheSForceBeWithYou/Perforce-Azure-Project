"""Shortest solution for a level, by breadth-first search over (position, lanterns lit).
Used by the tests to prove every shipped level can be won within max_steps."""
from collections import deque

from .game import MOVES
from .level import WALL


def solve(level, max_steps):
    """Returns the shortest winning move string, or None if there isn't one within max_steps."""
    lanterns = sorted(level.lanterns())
    index = {pos: i for i, pos in enumerate(lanterns)}
    everything = (1 << len(lanterns)) - 1
    start = (level.start, 0)
    seen = {start}
    queue = deque([(level.start, 0, "")])
    while queue:
        (x, y), mask, path = queue.popleft()
        if len(path) >= max_steps:
            continue
        for move, (dx, dy) in MOVES.items():
            nx, ny = x + dx, y + dy
            if level.tile(nx, ny) == WALL:
                continue
            nmask = mask | (1 << index[(nx, ny)]) if (nx, ny) in index else mask
            if nmask == everything and (nx, ny) == level.exit:
                return path + move
            state = ((nx, ny), nmask)
            if state not in seen:
                seen.add(state)
                queue.append(((nx, ny), nmask, path + move))
    return None
