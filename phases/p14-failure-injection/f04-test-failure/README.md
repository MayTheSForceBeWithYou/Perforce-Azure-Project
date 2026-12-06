# f04 · Test failure: the code compiles, the rules don't hold

[← Phase 14 exercises](../README.md)

**Scenario.** `dev1` submits "Balance: lanterns are worth half as much". It compiles. The build fails anyway.

**You practice:** reading test output, and deciding whether the code or the test is wrong.

## Break it

```powershell
./phases/p14-failure-injection/f04-test-failure/inject.ps1
```

The trigger starts the build.

## What you'll see

The build fails in **Build and test**, in the test step:

```text
FAIL: test_lighting_every_lantern_then_reaching_the_exit_wins (test_game.Play.test_lighting_every_lantern_then_reaching_the_exit_wins)
    self.assertEqual(r.score, 100 + 500 - 2)
AssertionError: 548 != 598
FAILED (failures=1)
BUILD FAILED in test: 1 failure(s), 0 error(s)
```

🔮 **Predict:** 598 is what the test expects. Where does 548 come from? Do the arithmetic before reading the diff.

## Where to look

1. **The console**: the `FAIL:` line names the test; the `AssertionError` gives expected and actual values.
2. **`build-info.json`**: `failed_step` is `test`, and `tests` counts the failures.
3. **The test itself**: [`game/tests/test_game.py`](../../../game/tests/test_game.py).
4. **The change**: `p4 describe -du <changelist>`.

## Evidence to collect

```text
p4 describe -du <changelist>                   (the description and the diff)
p4 filelog -m2 //game/main/src/lantern/game.py (the last two revisions of the file)
```

## Root cause

<details>
<summary>Open once you have a theory</summary>

The change replaced `score += scoring["lantern"]` with `score += scoring["lantern"] // 2`. One lantern is now worth 50, so the test's level scores 50 + 500 − 2 = 548 instead of 598. The code does what the description says; the test still describes the old rule.

</details>

## Repair

Decide first, because the repair depends on it:

- **The change was a mistake** (the usual case for a surprise): undo it. That's what `repair.ps1` does, with `p4 undo`.
- **The new rule is intended**: the test is out of date. Change the rule where it belongs (the `lantern` value in `config/game.json`, not a hard-coded `// 2`), update the test, and submit both in **one** changelist so the mainline is never red between them.

```powershell
./phases/p14-failure-injection/f04-test-failure/repair.ps1
```

## Verify

The build for the undo changelist succeeds, with `tests.failures` 0 in `build-info.json`.

## Explain

A failing test isn't automatically a bug in the code: it says code and expectations disagree. The description, the review and the design notes ([`game/docs/design.md`](../../../game/docs/design.md)) tell you which side to change.

## Prevent

- Submit code and its tests together.
- Keep game rules in configuration, where a balance change is a data change with an obvious test update.
