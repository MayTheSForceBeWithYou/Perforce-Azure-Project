# e05 · A release stream and a label

[← Phase 8](../LESSON.md)

**The situation.** Release 1.0 is going to QA. The team needs a branch where only fixes go, and a precise, unchangeable record of what was handed over.

As `p4admin`: creating streams and locking labels are administrative.

## Steps

```powershell
./scripts/Enter-LabP4.ps1 -User p4admin
p4 --field "Parent=//game/main" --field "Type=release" --field "Name=rel-1.0" stream -o //game/rel-1.0 | p4 stream -i
p4 populate -S //game/rel-1.0 -r -d "Branch rel-1.0 from //game/main"
p4 changes -m1 //game/rel-1.0/...
```

🔮 **Predict:** a **release** stream sits *under* main in the hierarchy. Which direction will changes normally flow between it and main?

Mark exactly what goes to QA, then lock the label so it can't be moved:

```powershell
p4 tag -l rel-1.0-rc1 //game/rel-1.0/...@<<YOU SUPPLY: the change number above>>
p4 label -o rel-1.0-rc1 | ForEach-Object { $_ -replace '^Options:.*', "Options:`tlocked noautoreload" } | p4 label -i
p4 labels
p4 files @rel-1.0-rc1 | Measure-Object -Line
```

## What you'll see

```text
> p4 stream -i
Stream //game/rel-1.0 saved.
> p4 populate -S //game/rel-1.0 -r -d "Branch rel-1.0 from //game/main"
28 files branched (change 16).
> p4 tag -l rel-1.0-rc1 //game/rel-1.0/...@16
//game/rel-1.0/Jenkinsfile#1 - added
//game/rel-1.0/README.md#1 - added
…
> p4 labels
Label rel-1.0-rc1 … 'Created by p4admin. '
```

and `p4 files @rel-1.0-rc1` lists the 28 files.

## Explain

- A **release stream** is *more* stable than its parent. The streams rule is the same as in e03 and e04: **merge** from more stable to less stable, **copy** from less stable to more stable. So a fix is made in the release stream and then **merged** into main, so main has it too; new features never go into the release.
- A **label** names a set of file revisions. `p4 tag` attaches the label to the files given (here: everything in the release stream as of one changelist). `locked` stops anyone moving it, and `noautoreload` keeps it in the database. Then "rel-1.0-rc1" means the same files forever, even if the stream changes.
- A changelist number identifies *one moment of the whole server*; a label can pick **any** set of revisions, and it has a meaningful name. Jenkins can label what it builds (phase 10).
