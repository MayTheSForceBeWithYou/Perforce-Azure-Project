# Phase 8 · The sample game and the binary-asset workflow

[Course map](../../README.md#course-map) · Previous: [Phase 7](../p07-p4-structure/LESSON.md) · Next: Phase 9, Jenkins (lesson coming in the next part of the course)

**You already know** branching and merging in Git. **After this phase** you've worked like a small studio: locked a binary asset, shelved a change for review, moved work between streams, resolved a conflict, and marked a release with a label.

## 1. Goal

Get to know the game Perforce stores, then do the daily Perforce work a game team does, in five exercises, as two users at once.

## 2. AZ-104 objectives practiced

None: this is the Perforce half. (Phase 11 ties the game's build output back to Azure Storage.)

## 3. Perforce concepts introduced

| Concept | Exercise |
|---|---|
| **Exclusive open** (`+l`): one person at a time may edit an unmergeable file | [e01](e01-lock-binary-asset/README.md) |
| **Changelists**: pending, numbered, submitted | all |
| **Shelving**: storing a pending change on the server, without submitting, for review or hand-over | [e02](e02-shelve-and-unshelve/README.md) |
| **Branching between streams**: `populate`, `copy` up, `merge` down | [e03](e03-integrate-dev-to-main/README.md) |
| **Resolve**: combining two lines of history; conflicts | [e04](e04-resolve-a-conflict/README.md) |
| **Release streams and labels**: marking exactly which file revisions shipped | [e05](e05-label-a-release/README.md) |

## 4. Prerequisites

- Phases 6 and 7 (P4 running; you can use `Enter-LabP4.ps1`).
- **Two PowerShell terminals**: one for `artist1`, one for `dev1`. Environment variables (`P4USER`, `P4CLIENT`) belong to each terminal, so each terminal is one person.
- Python 3 on your workstation, for building the game locally (optional).

## 5. Estimated time

2–3 hours for the five exercises; you can split them across sessions.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**.

## 7. Files

- [`game/README.md`](../../game/README.md) and [`game/docs/design.md`](../../game/docs/design.md): the game, and which file type each folder uses
- [`game/tools/build.py`](../../game/tools/build.py), [`game/tools/gen_assets.py`](../../game/tools/gen_assets.py)
- [`config/p4/seed-game.sh`](../../config/p4/seed-game.sh): how the game got into `//game/main` (code as `dev1`, assets as `artist1`)
- The exercises: `e01`–`e05` below

## 8. Commands

### 8.1 Meet the game

Lantern Keeper is a small grid puzzle in Python: walk the keeper to every lantern, then to the exit. Its levels are 1–5 MB binary files, so they behave like real game assets: big, and impossible to merge.

```powershell
cd game
python tools/build.py --generate-assets --changelist local --build-number 0
Get-Content out/build-info.json
cd ..
```

🔮 **Predict:** the build prints a package hash. Will a colleague building the same files get the same hash? ([`game/README.md`](../../game/README.md) answers it.)

### 8.2 One workspace per person

In **terminal A** (the artist):

```powershell
./scripts/Enter-LabP4.ps1 -User artist1
New-Item -ItemType Directory -Force C:\p4ws\ws-artist1 | Out-Null
p4 --field "Root=C:\p4ws\ws-artist1" client -S //game/main -o ws-artist1 | p4 client -i
$env:P4CLIENT = 'ws-artist1'; Set-Location C:\p4ws\ws-artist1
p4 sync -q
```

In **terminal B** (the programmer), the same with `dev1` and `ws-dev1`. If you did phase 7 in this session, the workspaces already exist: just set `P4CLIENT`, change to the folder and `p4 sync`.

```powershell
p4 changes -m5 //game/main/...
p4 filelog -m3 //game/main/assets/levels/tower.level
p4 files //game/main/assets/... | Select-Object -First 5
```

🔮 **Predict:** the files `p4 sync` wrote are read-only. Why does Perforce do that?

### 8.3 The exercises

Do them in order: each starts from where the previous one left the depot.

1. [e01 · Lock a binary asset](e01-lock-binary-asset/README.md)
2. [e02 · Shelve and unshelve](e02-shelve-and-unshelve/README.md)
3. [e03 · From a development stream to main](e03-integrate-dev-to-main/README.md)
4. [e04 · Resolve a conflict](e04-resolve-a-conflict/README.md)
5. [e05 · A release stream and a label](e05-label-a-release/README.md)

## 9. Expected output

Each exercise lists its own. All of them were run against a real P4 Server 2026.2 by the lab's end-to-end test ([`tests/integration/p4-exercises.sh`](../../tests/integration/p4-exercises.sh)), and the outputs quoted are what it printed.

## 10. Verification

You can explain, without the exercise text, how you'd stop two artists from losing each other's work, how to get a change reviewed before submitting it, and how to tell exactly which revisions a release contains. Record each exercise's key output in [`PROGRESS.md`](../../PROGRESS.md).

## 11. Explanation

### Why Perforce, for this game

- **Size.** The levels are megabytes each. In Perforce a workspace holds only the revisions you sync; the server holds the history. In Git every clone holds every version of every level.
- **Locking.** Binary files can't be merged. P4's `+l` file type makes "check out" exclusive, and the server enforces it for everyone.
- **One history, numbered by the server.** A changelist number identifies the state of the whole server at one moment, which is what makes "build changelist 42" exact (phase 10).

### Files are read-only until you open them

`p4 sync` writes files read-only. To change one, you **open** it (`p4 edit`), which tells the server, and anyone who asks (`p4 opened -a`), who is working on what. For `+l` files it's also what takes the lock.

### Streams: merge down, copy up

The rule of thumb for streams: **merge down** from the more stable stream (main) into the less stable one (dev) often, resolving conflicts there; **copy up** from dev to main only when dev is good, and it's then a clean copy. The stream specs (`toparent`, `fromparent`) are what allows each direction.

### Workspaces and the free tier

Each workspace counts toward the 20 the free tier allows, Jenkins' included (two per job and agent). Delete the ones you no longer need: `p4 client -d ws-dev1-dev`. `config/p4/admin/remove-stale-workspaces.sh` lists unused ones.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Access to the path … is denied` when you save a file | It's read-only: not opened | `p4 edit <file>` first |
| `file(s) not on client` | Not synced, or outside your workspace's stream | `p4 sync`; check `P4CLIENT` and the current folder |
| `can't edit exclusive file already opened` | Someone else has a `+l` file open | `p4 opened -a <file>`; ask them to submit or revert |
| `must resolve … before submitting` | A merge left files to resolve | `p4 resolve`, then submit |
| `Client 'ws-x' unknown` | Workspace not created on *this* server (each session's server is new) | Recreate it (8.2) |

## 13. Checkpoint questions

1. Two artists need to change the same level today. What's the safest workflow?
2. When would you shelve instead of submitting?
3. Why merge down before copying up?
4. A label and a changelist number both identify a set of revisions. When is a label the better choice?
5. Why does `p4 opened -a` matter more in a studio than `git status` does?

Answers: [`answers/p08-game-and-assets/ANSWERS.md`](../../answers/p08-game-and-assets/ANSWERS.md).

## 14. Cleanup

Revert anything still open (`p4 opened` in each terminal), then delete the workspaces you won't use again:

```powershell
p4 client -d ws-dev1-dev
```

Keep `ws-dev1` and `ws-artist1` if you continue in this session. End the session with `./scripts/Remove-Lab.ps1 -Mode Session`.
