# Phase 8 answers

1. **Two artists, one level, one day.** They can't both edit it: `+l` lets only one have it open. The first opens it, makes their change, and submits (or shelves it for review); the second syncs the new revision and then opens it. If the work is genuinely parallel, split the content into separate files (level sections, layers) so each person locks only what they change. Use `p4 opened -a` to see who has what.

2. **Shelve instead of submit** when the change must be reviewed first, when you hand it over to someone else, when you move work between your own workspaces or machines, or when you want a pre-submit build of exactly that change. A shelf is on the server (backed up, visible to others) but isn't in the submitted history.

3. **Merge down before copying up.** Merging down brings main's newer changes into dev, where conflicts are resolved and the result can be built and tested without risk to main. Main then receives a **copy** of an already-merged state. P4 enforces it: `p4 copy` refuses if the child is missing changes from its parent.

4. **Label vs changelist.** A changelist number is one moment of the whole server: fine for "build exactly this". A label is a named, arbitrary set of revisions: it can combine files from different moments (a release plus one later hotfix), be locked against changes, and carries a name people use ("rel-1.0-rc1"). Use a label when a set of files must be referred to and protected over time.

5. **`p4 opened -a` vs `git status`.** In Git, what you're editing is private until you push, so nobody knows two people are changing the same file until they merge. With unmergeable binaries that's too late. P4's server knows every open file across the studio, so you see the collision before you start, and `+l` prevents it.
