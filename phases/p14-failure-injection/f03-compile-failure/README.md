# f03 · Compile failure: a syntax error reaches the mainline

[← Phase 14 exercises](../README.md)

**Scenario.** `dev1` submits "Speed up keeper movement" late on a Friday. The trigger starts a build within seconds, and it fails.

**You practice:** reading a build log from the top of the failure, using `build-info.json`, finding the guilty change with `p4 describe`, and reversing it with `p4 undo`.

## Break it

```powershell
./phases/p14-failure-injection/f03-compile-failure/inject.ps1
```

`dev1` submits an edit to `src/lantern/game.py`. You don't start the build: the P4 `change-commit` trigger does.

## What you'll see

A new build, named after the new changelist, fails in **Build and test**:

```text
+ python3 tools/build.py --changelist 7 --build-number 7 --stream //game/main --agent agent-linux-01 --out out
BUILD FAILED in compile:   File "/home/jenkins/agent/workspace/lantern-keeper/src/lantern/game.py", line 48
SyntaxError: '(' was never closed
==> FAILURE: changelist 7, build 7 -> out/build-info.json
```

🔮 **Predict:** which file, which line, which changelist, and who submitted it? Answer from the evidence, not from this page.

## Where to look

1. **The console**: the first `FAILED` line, not the last line. The last lines only say the step failed.
2. **`build-info.json`**, archived with the build: `result`, `failed_step`, `message`, `changelist`.
3. **Perforce**: what did that changelist change?

## Evidence to collect

```text
p4 describe -du <changelist>                   (who, when, the description, and the diff)
p4 filelog -m3 //game/main/src/lantern/game.py (the file's recent history)
p4 annotate -c //game/main/src/lantern/game.py (which change last touched each line)
```

## Root cause

<details>
<summary>Open once you have a theory</summary>

The submitted `game.py` ends with `def faster_moves(moves:`, an unclosed parenthesis. `tools/build.py` byte-compiles every source file first (its "compile" gate), so the build stops there, before the tests or packaging. `p4 describe -du` shows the line, the author (`dev1`) and the misleading description.

</details>

## Repair

```powershell
./phases/p14-failure-injection/f03-compile-failure/repair.ps1
```

It runs, as `dev1`:

```text
p4 undo //game/main/...@=<bad changelist>
p4 submit -d "Undo change <bad changelist> (it broke the build)"
```

`p4 undo` opens the files with their content from before that change. Submitting creates a **new** changelist: the history keeps both, nothing is erased. The trigger starts a build that succeeds.

## Verify

- The build for the undo changelist succeeds.
- `p4 filelog -m3 //game/main/src/lantern/game.py` shows the bad change and the undo on top of it.

## Explain

- Undo, then fix forward: the mainline goes green again in minutes, and the developer fixes the change at leisure (in `//game/dev`, or shelved for review).
- A compile gate catches syntax errors in seconds, before the slower test step.

## Prevent

- Develop in `//game/dev` and merge down to main only from a green build.
- Run `python tools/build.py --generate-assets` locally before submitting.
- A pre-submit build of a *shelved* change (phase 10) catches this before it reaches main.
