# Phase 7 · Depots, streams, users, groups, protections, typemaps and triggers

[Course map](../../README.md#course-map) · Previous: [Phase 6](../p06-p4-install/LESSON.md) · Next: [Phase 8, the game and binary assets →](../p08-game-and-assets/LESSON.md)

**You already know** Git branches and repository permissions. **After this phase** you can read every part of the server's configuration from the spec files in Git, explain how P4's structure differs from Git's, and predict what a user may do from the protections table.

## 1. Goal

Understand the structure `seed-p4.sh` created in phase 6, from the repository's spec files, then check it against the live server, and test the rules it enforces.

## 2. AZ-104 objectives practiced

None directly: this is the Perforce half of the course. The least-privilege thinking is the same as Azure RBAC's (phase 2), and the comparison helps with both.

## 3. Perforce concepts introduced

| Concept | What it is | Git's nearest equivalent |
|---|---|---|
| **Depot** | A top-level namespace in the server (`//game`) | A repository |
| **Stream depot** | A depot whose branches are **streams**, with a hierarchy and rules | — |
| **Stream** | A branch with a type and a parent: `//game/main` (mainline), `//game/dev` (development, child of main) | A branch, plus the flow between branches as data |
| **Changelist** | A numbered, atomic set of file changes, pending until submitted | A commit (but numbered by the server, globally) |
| **Workspace** (client) | Your mapping of depot files onto your disk; the server tracks what you have | A clone's working tree (but the server knows its state) |
| **User**, **group** | Accounts and the groups protections refer to; standard users count toward the 5-user free tier | Accounts, teams |
| **Protections table** | Who may do what, on which paths, from which hosts; evaluated top to bottom | Branch protection, repository roles |
| **Typemap** | Which file type a new file gets, by path: `text`, `binary+l` (exclusive lock), `+S16` (keep 16 revisions) | `.gitattributes` |
| **Trigger** | A script the server runs at a point in a command (`change-submit`: before a submit commits) | A server-side hook |

## 4. Prerequisites

Phase 6: P4 is running, and `./scripts/Enter-LabP4.ps1 -User p4admin` works in your terminal.

## 5. Estimated time

60 minutes.

## 6. Estimated Azure cost for this phase

Core's **$0.154 per hour**.

## 7. Files

All in [`config/p4/specs/`](../../config/p4/specs/), applied by [`seed-p4.sh`](../../config/p4/seed-p4.sh):

- [`user-*.txt`](../../config/p4/specs/user-dev1.txt): five users (four standard, one operator)
- [`group-*.txt`](../../config/p4/specs/group-build.txt): `developers`, `artists`, `build`, `p4lab-admins`, `p4lab-automation`
- [`protect.txt`](../../config/p4/specs/protect.txt): the protections table
- [`depot-game.txt`](../../config/p4/specs/depot-game.txt), [`stream-main.txt`](../../config/p4/specs/stream-main.txt), [`stream-dev.txt`](../../config/p4/specs/stream-dev.txt)
- [`typemap.txt`](../../config/p4/specs/typemap.txt)
- [`triggers.txt`](../../config/p4/specs/triggers.txt) and the trigger scripts [`check-submit.py`](../../config/p4/triggers/check-submit.py), [`notify-jenkins.sh`](../../config/p4/triggers/notify-jenkins.sh)
- [`configurables.txt`](../../config/p4/specs/configurables.txt)
- [`config/p4/admin/license-report.sh`](../../config/p4/admin/license-report.sh)

## 8. Commands

Run these as `p4admin` (`./scripts/Enter-LabP4.ps1 -User p4admin`).

### 8.1 Read the spec files first

Read [`protect.txt`](../../config/p4/specs/protect.txt). 🔮 **Predict**, and write down: may `artist1` see `//game/main/src/lantern/game.py`? Open it for edit? May `svc-jenkins` submit anything?

### 8.2 Compare with the live server

```powershell
p4 depots
p4 streams
p4 users -a
p4 groups
p4 protect -o
p4 typemap -o
p4 triggers -o
p4 license -u
```

### 8.3 Ask the server what a user may do

```powershell
p4 protects -u svc-jenkins //game/...
p4 protects -u artist1 //game/main/assets/...
p4 protects -u artist1 //game/main/src/...
```

### 8.4 Test the protections as the artist

```powershell
./scripts/Enter-LabP4.ps1 -User artist1
New-Item -ItemType Directory -Force C:\p4ws\ws-artist1 | Out-Null
p4 --field "Root=C:\p4ws\ws-artist1" client -S //game/main -o ws-artist1 | p4 client -i
$env:P4CLIENT = 'ws-artist1'; Set-Location C:\p4ws\ws-artist1
p4 sync -q
p4 files //game/main/src/lantern/game.py           # 🔮 predict
p4 edit //game/main/assets/levels/meadow.level
p4 revert //...
```

`p4 --field "Name=value" client -o` fills in the workspace spec without opening an editor; `p4 client -i` saves it.

### 8.5 Test the submit trigger

```powershell
./scripts/Enter-LabP4.ps1 -User dev1
New-Item -ItemType Directory -Force C:\p4ws\ws-dev1 | Out-Null
p4 --field "Root=C:\p4ws\ws-dev1" client -S //game/main -o ws-dev1 | p4 client -i
$env:P4CLIENT = 'ws-dev1'; Set-Location C:\p4ws\ws-dev1
p4 sync -q
Set-Content build.log 'junk'
p4 add build.log
p4 submit -d "Add the build log"            # 🔮 predict
p4 revert build.log; Remove-Item build.log
p4 changes -s pending -c ws-dev1            # the failed submit left a numbered pending changelist
p4 change -d <<YOU SUPPLY: the number p4 changes printed>>
```

You can't reproduce a case collision from Windows: NTFS treats `Assets` and `assets` as the same folder, so the new file lands in `assets`. That's exactly why the check is a **server-side** trigger. A teammate on Linux or macOS *can* create `Assets/` next to `assets/`, and the trigger refuses it. The lab's end-to-end test ([`tests/integration/run-local-pipeline.sh`](../../tests/integration/run-local-pipeline.sh)) submits one from Linux and checks the refusal.

## 9. Expected output

From the lab's own end-to-end test (your dates and change numbers differ):

```text
> p4 depots
Depot depot 2026/12/05 local depot/... 'Default depot'
Depot game 2026/12/05 stream 1 game/... 'Sample game: source, assets, pipeline. '
> p4 streams
Stream //game/dev development //game/main 'dev'
Stream //game/main mainline none 'main'
> p4 protects -u svc-jenkins //game/...
read group build * //game/...
> p4 license -u
... userCount 4
... userSoftLimit 5
... clientSoftLimit 20
... fileSoftLimit 1000
```

8.4:

```text
//game/main/src/lantern/game.py - protected namespace - access denied.
//game/main/assets/levels/meadow.level#1 - opened for edit
```

8.5:

```text
Submit validation failed -- fix problems then use 'p4 submit -c 6'.
'check-submit' validation failed: Changelist 6 rejected by check-submit:
  - //game/main/build.log: build.log is build output or OS/editor litter; don't submit it.
```

and, from the end-to-end test's Linux submit, `'Assets' differs only by case from existing '//game/main/assets'. Use the existing spelling.`

## 10. Verification

You can answer 8.1's predictions from the evidence. Record phase 7 in [`PROGRESS.md`](../../PROGRESS.md): the `p4 protects` outputs and the trigger messages.

## 11. Explanation

### The protections table

```text
write group developers * //game/...
write group artists * //game/...
write group artists * -//game/.../src/...
read group build * //game/...
super user op-backup * //...
super user p4admin * //...
```

- Lines are read top to bottom; for a given user and path, **later lines override earlier ones**.
- A line starting with `-` on the path is an **exclusion**: it takes the path away. The lab's end-to-end test showed what that means in practice: after `write group artists * -//game/.../src/...`, artists can't see, sync or open anything under `src/`, while everything else stays writable for them. (A `=write` line, by contrast, removes only one right. The test showed artists could still *open* code under the old `=write` line, so the lab switched to the plain exclusion.)
- `svc-jenkins` (group `build`) may only **read**: Jenkins never submits.
- `p4admin`'s super line is **last**, so no line above it can lock the administrator out.
- A user who matches **no** line has no access and can't even log in: phase 14's [f01](../p14-failure-injection/f01-p4-permissions/README.md).

### Users, licences and the free tier

Four **standard** users (`p4admin`, `svc-jenkins`, `dev1`, `artist1`) count toward the 5-user limit; `op-backup` is an **operator** user, which needs no licence but may run only administration commands. `dm.user.noautocreate=2` means only a super user can create users, so a typo in a P4USER can't quietly use up a licence. `p4 license -u` shows the **soft limits** (5 users, 20 workspaces, 1,000 files once over either). The server enforces the file limit only when you exceed the others.

### Streams

`//game/main` is the **mainline**: Jenkins builds it. `//game/dev` is a **development** stream: changes are *merged down* from main into dev, and *copied up* from dev to main when they're ready. A stream's spec (parent, type, options like `toparent fromparent`) is data on the server, so the flow is enforced, not just convention. Phase 8's exercises use it.

### Typemap

New files get their type from the first matching line. Art, audio and levels are `binary+l`: binary, and **exclusive open**, because two people can't merge a level file. Generated files are `+S16` (only the newest 16 revisions are stored), shell scripts `text+x`. Everything else is `text`. `seed-game.sh` also normalizes file permissions before adding, because `p4 add` records the executable bit: files copied from Windows could otherwise arrive as `text+x` (the end-to-end test caught that too).

### Triggers

- **`check-submit`** (`change-submit`): runs before a submit commits. It rejects empty descriptions, build and OS litter, and paths that differ from existing ones only by case. A failed submit leaves a numbered pending changelist behind, for you to fix and resubmit (or delete).
- **`notify-jenkins`** (`change-commit`): runs after a submit and tells Jenkins to build (phase 10).

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `protected namespace - access denied` | The protections table excludes that path for you | `p4 protects -u <user> <path>` |
| `p4 client -i`: "Error in client specification" | A missing or bad field | `p4 client -o ws-x` to see the spec; check `Root` |
| `Submit validation failed` | A trigger rejected the changelist | Read the trigger's message; `p4 submit -c <n>` after fixing |
| `can't edit exclusive file already opened` | Someone has the `+l` file open | `p4 opened -a <file>` shows who (phase 8) |
| Users count grows unexpectedly | Someone created a user | `p4 users -a`; `dm.user.noautocreate=2` prevents accidents |

## 13. Checkpoint questions

1. In the protections table, what would happen if `super user p4admin * //...` were the *first* line?
2. Why does the `build` group get `read`, not `write`?
3. A new artist joins. Which spec files change, and what does that cost in licences?
4. Why is `.level` typed `binary+l` rather than plain `binary`?
5. Name one thing the submit trigger checks that a Git pre-commit hook couldn't enforce, and why.

Answers: [`answers/p07-p4-structure/ANSWERS.md`](../../answers/p07-p4-structure/ANSWERS.md).

## 14. Cleanup

Keep the two workspaces for phase 8. If you stop here: delete the pending changelists you created, then `./scripts/Remove-Lab.ps1 -Mode Session`. Workspaces count toward the free tier's 20; phase 8 shows how to remove them.
