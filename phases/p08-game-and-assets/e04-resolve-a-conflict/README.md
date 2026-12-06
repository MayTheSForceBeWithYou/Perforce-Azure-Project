# e04 · Resolve a conflict

[← Phase 8](../LESSON.md)

**The situation.** A hotfix on main and an experiment in dev both changed the same line. Merging main down into dev has to decide.

Terminal **B** is `dev1`, with `ws-dev1` (main) and `ws-dev1-dev` (dev) from e03.

## Steps

The hotfix, on main:

```powershell
$env:P4CLIENT = 'ws-dev1'; Set-Location C:\p4ws\ws-dev1
p4 sync -q
p4 edit config/game.json
(Get-Content config/game.json) -replace '"max_steps": 350', '"max_steps": 300' | Set-Content config/game.json
p4 submit -d "Hotfix on main: max_steps 300"
```

The experiment, in dev:

```powershell
$env:P4CLIENT = 'ws-dev1-dev'; Set-Location C:\p4ws\ws-dev1-dev
p4 sync -q
p4 edit config/game.json
(Get-Content config/game.json) -replace '"max_steps": 350', '"max_steps": 500' | Set-Content config/game.json
p4 submit -d "Dev: max_steps 500"
```

Now merge main down into dev. 🔮 **Predict:** what will `p4 resolve -am` (accept the merge automatically if it's safe) do?

```powershell
p4 merge -S //game/dev -r
p4 resolve -am
```

Resolve it yourself. Either interactively (`p4 resolve`, then `e` to edit, or `m` to open the merge tool), or as the steps below do: accept the merged file **with conflict markers**, then fix the file:

```powershell
p4 resolve -af
code config/game.json        # or notepad: remove the markers and keep the value you choose
python -c "import json; json.load(open('config/game.json'))"   # still valid JSON?
p4 submit -d "Merge down from //game/main: keep main's max_steps 300"
```

## What you'll see

```text
> p4 merge -S //game/dev -r
//game/dev/config/game.json#3 - integrate from //game/main/config/game.json#3
... must resolve content from //game/main/config/game.json#3
> p4 resolve -am
…\config\game.json - merging //game/main/config/game.json#3
Diff chunks: 0 yours + 0 theirs + 0 both + 1 conflicting
//ws-dev1-dev/config/game.json - resolve skipped.
> p4 resolve -af
Diff chunks: 0 yours + 0 theirs + 0 both + 1 conflicting
//ws-dev1-dev/config/game.json - edit from //game/main/config/game.json
```

and the file then contains four marker lines around the conflicting line:

```text
>>>> ORIGINAL //game/main/config/game.json#2
==== THEIRS //game/main/config/game.json#3
==== YOURS //ws-dev1-dev/config/game.json
<<<<
```

## Explain

- **Base, theirs, yours.** P4 compares both changes with their common ancestor (ORIGINAL, the `350` both started from). A line changed on only one side merges automatically; a line changed on both sides is a **conflict**.
- `-am` is the safe automatic mode: it never accepts a conflict, it skips it. `-af` forces the merge result in, markers included, so you can edit the file. `-at` would take theirs and `-ay` keep yours, for the whole file.
- **Merge down, then copy up.** Resolving in dev keeps main clean: main only ever receives a copy of something already merged and tested.
- The marker syntax is P4's, not Git's (`>>>> ORIGINAL`, `==== THEIRS`, `==== YOURS`, `<<<<`). A file left with markers would break the build, which is one more reason to resolve in dev.
