# e03 · From a development stream to main

[← Phase 8](../LESSON.md)

**The situation.** Game-balance experiments belong in `//game/dev`, not on the mainline Jenkins builds. When one is good, it goes to main.

Terminal **B** is `dev1`. The first step is an administrator's.

## Steps

`//game/dev` exists (phase 7) but is empty. An administrator branches main into it once. In any terminal, as `p4admin`:

```powershell
./scripts/Enter-LabP4.ps1 -User p4admin
p4 populate -S //game/dev -r -d "Populate //game/dev from //game/main"
./scripts/Enter-LabP4.ps1 -User dev1
```

`-S //game/dev -r` means "from this stream's parent, into the stream". 🔮 **Predict:** how many files will it branch, and does it copy their contents on the server?

**B** makes a workspace on the dev stream and changes a value there:

```powershell
New-Item -ItemType Directory -Force C:\p4ws\ws-dev1-dev | Out-Null
p4 --field "Root=C:\p4ws\ws-dev1-dev" client -S //game/dev -o ws-dev1-dev | p4 client -i
$env:P4CLIENT = 'ws-dev1-dev'; Set-Location C:\p4ws\ws-dev1-dev
p4 sync -q
p4 edit config/game.json
(Get-Content config/game.json) -replace '"max_steps": 400', '"max_steps": 350' | Set-Content config/game.json
p4 submit -d "Tighter step budget"
```

It's good. **Copy it up** to main, from B's main workspace:

```powershell
$env:P4CLIENT = 'ws-dev1'; Set-Location C:\p4ws\ws-dev1
p4 copy -S //game/dev
p4 submit -d "Copy up from //game/dev: tighter step budget"
p4 filelog -m3 //game/main/config/game.json
```

## What you'll see

```text
> p4 populate -S //game/dev -r -d "Populate //game/dev from //game/main"
28 files branched (change 9).
> p4 copy -S //game/dev
//game/main/config/game.json#1 - sync/integrate from //game/dev/config/game.json#2
> p4 filelog -m3 //game/main/config/game.json
... #2 change 11 integrate on … by dev1@ws-dev1 (text) 'Copy up from //game/dev: tighte'
... ... copy from //game/dev/config/game.json#2
... #1 change 3 add on … by dev1@seed-dev1 (text) 'Import Lantern Keeper: source, '
... ... branch into //game/dev/config/game.json#1
```

The copy-up submit to main fires the change-commit trigger: once Jenkins is set up (phase 10), it builds.

## Explain

- `populate` branches without a workspace. On the server, branched files are **lazy copies**: they point at the same archive content until they change, so branching 1–5 MB levels costs almost nothing.
- **Copy up** makes the parent identical to the child for those files. It's allowed only when the child already contains everything from the parent; otherwise P4 tells you to **merge down** first (e04).
- `filelog` shows the integration history: where each revision came from. That's what makes "what's in main, and from where" answerable.
