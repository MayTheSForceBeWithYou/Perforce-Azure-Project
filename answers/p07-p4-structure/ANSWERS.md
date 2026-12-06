# Phase 7 answers

1. **Super line first.** Later lines override earlier ones, so any line after it that matched `p4admin` could reduce or remove its access: an exclusion like `write user * * -//game/...` would lock the administrator out of `//game`. Putting the super line last guarantees nothing can override it.

2. **`build` gets read only.** Jenkins syncs and builds; it never needs to change the depot. If its credentials leaked, read access limits the damage to reading code, not rewriting it. Release labels (phase 10) are a deliberate exception you'd grant narrowly if needed.

3. **A new artist.** Add `config/p4/specs/user-<name>.txt` (Type `standard`), add the name to `group-artists.txt`'s `Users`, map a Key Vault secret for the password (`secret_for_user` in `config/p4/lib.sh` and `Get-LabSecretCatalog`), then re-run `seed-p4.sh`. It costs one of the 5 licences: with `p4admin`, `svc-jenkins`, `dev1` and `artist1`, that's the last one. Over 5, the whole server drops to the 1,000-file limit.

4. **`binary+l` for levels.** Binary files can't be merged, so if two people edited the same level in parallel, one person's work would be lost at submit. `+l` (exclusive open) allows only one person to have the file open for edit at a time; the second gets an error naming who has it.

5. **Something a Git hook couldn't enforce.** The case-collision check compares new paths with **what already exists on the server**, at submit time, for every client, on every platform. A Git pre-commit hook runs on the developer's machine, can be skipped (`--no-verify`) and only sees that clone. A server-side `change-submit` trigger can't be bypassed by the client.
