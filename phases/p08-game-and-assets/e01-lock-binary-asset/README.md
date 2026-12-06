# e01 · Lock a binary asset

[← Phase 8](../LESSON.md)

**The situation.** The artist is rebaking the lighting in the tower level. Meanwhile the programmer wants to tweak the same level. Level files can't be merged.

Terminal **A** is `artist1` in `ws-artist1`; terminal **B** is `dev1` in `ws-dev1` (phase 8, section 8.2).

## Steps

**A** opens the level:

```powershell
p4 edit assets/levels/tower.level
```

**B** tries too. 🔮 **Predict** first:

```powershell
p4 edit assets/levels/tower.level
```

**B** looks at who has it:

```powershell
p4 opened -a //game/main/assets/...
```

**A** finishes and submits. (In a real studio the artist would have changed the file. Here, keep its bytes as they are, because the build checks the assets against a manifest. Perforce submits the unchanged file as a new revision.)

```powershell
p4 submit -d "Rebake tower lighting"
```

**B** gets the new revision and tries again:

```powershell
p4 sync -q
p4 edit assets/levels/tower.level
p4 filelog -m2 //game/main/assets/levels/tower.level
p4 revert assets/levels/tower.level
```

## What you'll see

```text
B> p4 edit assets/levels/tower.level
//game/main/assets/levels/tower.level - can't edit exclusive file already opened for edit
... //game/main/assets/levels/tower.level - also opened by artist1@ws-artist1

B> p4 opened -a //game/main/assets/...
//game/main/assets/levels/tower.level#1 - edit default change (binary+l) by artist1@ws-artist1 *exclusive*

B> p4 filelog -m2 //game/main/assets/levels/tower.level
... #2 change 7 edit on … by artist1@ws-artist1 (binary+l) 'Rebake tower lighting'
... #1 change 4 add on … by artist1@seed-artist1 (binary+l) 'Add art, audio and the three le'
```

## Explain

- `binary+l` came from the typemap (phase 7). The server enforces the lock: B's own workspace never had a chance to edit the file.
- The lock lasts until A **submits or reverts**. A lock left on a holiday is a real studio problem: an admin can release it with `p4 revert -C ws-artist1 //...` as a super user, or remove the stale workspace.
- `p4 opened -a` is the studio's "who is working on what" board.

## Try next

`p4 lock` locks a file that *isn't* `+l` for the time you have it open: useful for a one-off big text change. Try it on `docs/design.md`, then `p4 unlock`.
