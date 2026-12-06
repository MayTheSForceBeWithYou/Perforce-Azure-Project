# Lantern Keeper: design notes

A one-screen grid puzzle. The keeper starts on **S**, lights every lantern (**L**) by stepping on it, then walks to the exit (**E**). Walls (**#**) block. Every step costs a point, every lantern earns 100, finishing earns 500. Run out of steps and the night wins.

## Files

| Folder | Owner | Perforce file type | Why |
|---|---|---|---|
| `src/` | programmers | `text` | merges line by line |
| `config/` | programmers | `text`; `config/loc/*.json` is `utf8` | translations contain non-ASCII text |
| `assets/art`, `assets/audio`, `assets/levels` | artists, designers | `binary+l` | can't be merged, so only one person may edit at a time |
| `tools/` | build engineers | `text` | `gen_assets.py` regenerates the assets; `build.py` builds |

Levels are 1–5 MB each. The extra bytes stand in for baked lighting and navigation data, so they behave like real level files: large, binary, unmergeable.

## Playing

```text
python -m lantern.main --level meadow --moves DDRRRUULRRDD   (run from src/, with assets/ generated)
```
