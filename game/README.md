# Lantern Keeper (sample game)

The game project the lab stores in Perforce and builds with Jenkins. Python standard library only, so it builds the same way on the Linux and Windows agents. [`config/p4/seed-game.sh`](../config/p4/seed-game.sh) imports it into `//game/main`: code as `dev1`, assets as `artist1`.

| Path | What |
|---|---|
| [`src/lantern/`](src/lantern/) | Game rules ([`game.py`](src/lantern/game.py)), the binary level format ([`level.py`](src/lantern/level.py)), a solver the tests use, a command line |
| [`config/`](config/) | Game settings and the English text (`loc/en.json`, UTF-8 without a byte-order mark) |
| [`docs/design.md`](docs/design.md) | Rules, and which Perforce file type each folder uses |
| [`tests/`](tests/) | `unittest` tests: rules, level format, assets, packaging |
| [`tools/gen_assets.py`](tools/gen_assets.py) | Generates the art, audio and 1–5 MB levels, byte-identical on every machine ([manifest](tools/asset-manifest.json)) |
| [`tools/build.py`](tools/build.py) | compile → check assets → test → package → `build-info.json` |

Assets aren't in Git (they're generated, and big binaries belong in Perforce). To build locally:

```text
python tools/build.py --generate-assets --changelist local --build-number 0
python -m unittest discover -s tests
```

The package is reproducible: the same changelist and build number give the same zip bytes on any agent, and `inputs_sha256` in `build-info.json` is the same for every build of one changelist.
