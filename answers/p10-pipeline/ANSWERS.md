# Phase 10 answers

1. **`change-commit`, not `change-submit`.** A `change-submit` trigger runs before the submit is committed, and its exit code decides whether the submit happens: a slow or unreachable Jenkins would block or fail everyone's submits. A `change-commit` trigger runs after the change is committed, so it can only report. Starting a build is a consequence of the submit, not a condition for it.

2. **Building 120 when the stream's newest change at or before 120 is 117.** Perforce reads `@120` as "the files as of changelist 120", which for this stream are the files of 117: it syncs those without an error. The pipeline compares the change it synced (117, in `P4_CHANGELIST`) with the one requested (120) and fails the build with "Changelist 120 isn't a submitted change in //game/main". Without that check, the build would be reported as 120 while it built 117 (phase 14 [f02](../../phases/p14-failure-injection/f02-failed-sync/README.md)).

3. **The submit that changes the Jenkinsfile.** The new pipeline. The job reads the Jenkinsfile from `//game/main` at the start of each build (a lightweight checkout of the latest revision), and the submit has already been committed when the trigger starts that build.

4. **Three changes missed.** The manual build without a pin builds the newest change, whose files include the other two: all three are *built*, together, in one build named after the newest. The two earlier changes don't get builds of their own. If you need to know whether each one built on its own (to find which change broke something), build them one by one with `-Changelist`.

5. **The token from Key Vault at every submit.** A token in a file on the P4 VM would be one more copy of a secret on a disk, readable by anyone who gets the `perforce` account or a copy of the disk (a snapshot, phase 13), and it would go stale when the token is replaced. Read from Key Vault, it exists only in the trigger's memory for the length of one `curl`, every read is in the Key Vault audit log (phase 12), and replacing it needs no change on the P4 VM.
