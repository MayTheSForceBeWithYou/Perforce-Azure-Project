"""Level files (.level): a small binary header and grid, padded to a realistic asset size.

Layout (little-endian):
    magic    4 bytes  b"LKLV"
    version  u16      1
    width    u16
    height   u16
    seed     u32      the generator seed (for provenance)
    grid     width*height bytes, one tile per byte (see TILES)
    padding  the rest of the file: lighting/baked data stand-in, ignored by the game

The padding is why the files are megabytes: real level files carry baked lighting,
navigation meshes and so on. Big binaries are what make file locking matter in Perforce.
"""
import struct

MAGIC = b"LKLV"
HEADER = struct.Struct("<4sHHHI")
TILES = {0: "floor", 1: "wall", 2: "lantern", 3: "start", 4: "exit"}
FLOOR, WALL, LANTERN, START, EXIT = range(5)


class LevelError(ValueError):
    """The file isn't a valid level."""


class Level:
    def __init__(self, width, height, grid, seed=0):
        if len(grid) != width * height:
            raise LevelError(f"grid has {len(grid)} tiles, expected {width * height}")
        self.width, self.height, self.grid, self.seed = width, height, bytes(grid), seed
        starts = [i for i, t in enumerate(self.grid) if t == START]
        exits = [i for i, t in enumerate(self.grid) if t == EXIT]
        if len(starts) != 1 or len(exits) != 1:
            raise LevelError("a level needs exactly one start and one exit")
        if any(t not in TILES for t in self.grid):
            raise LevelError("unknown tile value")
        self.start = divmod(starts[0], width)[::-1]   # (x, y)
        self.exit = divmod(exits[0], width)[::-1]

    def tile(self, x, y):
        if not (0 <= x < self.width and 0 <= y < self.height):
            return WALL
        return self.grid[y * self.width + x]

    def lanterns(self):
        return {divmod(i, self.width)[::-1] for i, t in enumerate(self.grid) if t == LANTERN}

    def to_bytes(self, total_size=0, padding=b""):
        body = HEADER.pack(MAGIC, 1, self.width, self.height, self.seed) + self.grid
        if total_size:
            if len(body) + len(padding) < total_size:
                raise LevelError("padding too short for the requested size")
            body += padding[: total_size - len(body)]
        return body


def parse(data):
    """Reads a level from bytes. Raises LevelError for anything malformed."""
    if len(data) < HEADER.size:
        raise LevelError("file too short")
    magic, version, width, height, seed = HEADER.unpack_from(data)
    if magic != MAGIC:
        raise LevelError("not a Lantern Keeper level (bad magic)")
    if version != 1:
        raise LevelError(f"unsupported level version {version}")
    end = HEADER.size + width * height
    if len(data) < end:
        raise LevelError("grid is truncated")
    return Level(width, height, data[HEADER.size:end], seed)


def load(path):
    with open(path, "rb") as fh:
        return parse(fh.read())
