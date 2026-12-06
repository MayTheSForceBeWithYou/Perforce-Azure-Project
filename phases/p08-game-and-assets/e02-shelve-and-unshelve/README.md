# e02 · Shelve and unshelve: a change reviewed before it's submitted

[← Phase 8](../LESSON.md)

**The situation.** The programmer has an edit that needs someone else to look at it before it goes into main. Nothing should be submitted yet.

Terminal **B** is `dev1`; terminal **A** is `artist1`, playing the reviewer.

## Steps

**B** edits a file, then puts the edit in its own numbered changelist:

```powershell
p4 edit docs/design.md
Add-Content docs/design.md "`nA note for review."
p4 --field "Description=Design note, for review" change -o | p4 change -i
```

🔮 **Predict:** what will `p4 shelve` change on the server, and what will it change in B's workspace?

```powershell
p4 shelve -c <<YOU SUPPLY: the change number p4 printed>>
p4 revert -c <<YOU SUPPLY: the same number>> //...
```

**A** reviews it, then brings it into their own workspace:

```powershell
p4 describe -S -du <change number>
p4 unshelve -s <change number>
Get-Content docs/design.md -Tail 2
p4 revert //...
```

**B** cleans up: deletes the shelf, then the empty changelist.

```powershell
p4 shelve -d -c <change number>
p4 change -d <change number>
```

## What you'll see

```text
B> p4 --field "Description=Design note, for review" change -o | p4 change -i
Change 8 created with 1 open file(s).
B> p4 shelve -c 8
Shelving files for change 8.
edit //game/main/docs/design.md#1
Change 8 files shelved.
A> p4 unshelve -s 8
//game/main/docs/design.md#1 - unshelved, opened for edit
```

`p4 describe -S -du 8` shows the shelved diff, ending with the line B added.

## Explain

- A **shelf** stores the files of a pending changelist on the server, without submitting them. Anyone with access can see it (`describe -S`) or copy it into their workspace (`unshelve`). The submitted history doesn't change.
- Uses in a studio: code review before submit; handing work to a colleague; moving work between your own machines; a pre-submit build (phase 10 discusses it).
- `p4 change -o | p4 change -i` with `--field` creates the changelist without opening an editor. Without it, `p4 change` opens your editor on the spec.
