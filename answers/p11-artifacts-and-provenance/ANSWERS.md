# Phase 11 answers

1. **Owner, but no blob download.** Owner (and Contributor) are control-plane roles: they manage the account (settings, keys, firewall), not the data in it. With `--auth-mode login`, reading a blob needs a data-plane role such as Storage Blob Data Reader. An Owner *could* grant themselves that role, or read the data with an account key, but the lab disables shared key access, so the role is the only way.

2. **Proof 1 passed, proof 3 failed.** The package matches what the build recorded, but it wasn't built from the changelist the record names (or the build wasn't reproducible). Possibilities: the agent's workspace held files that weren't in the changelist (a leftover or modified file), the build used something outside the workspace, someone replaced both the package and `build-info.json`, or your own rebuild is wrong (not `LineEnd: unix`, wrong build number, not synced to exactly `@N`). Check your side first, then compare `inputs_sha256`: if that matches, the inputs were right and the difference is in packaging.

3. **Agents can't delete backups.** Their Storage Blob Data Contributor assignments are scoped to the `artifacts` and `build-metadata` **containers**, not the account. Azure RBAC grants nothing outside an assignment's scope, so in `p4-backups` the agent identity has no rights at all.

4. **A leaked user delegation SAS.** Revoke the user delegation keys: `az storage account revoke-delegation-keys`. That invalidates **every** user delegation SAS issued for that account, by anyone. Other ways it stops working: removing the signer's data role, or waiting for the expiry (one hour here). Short expiries are what makes a leak survivable.

5. **The build number isn't in `inputs_sha256`.** So the hash identifies the source, not the build event: two builds of the same changelist, on any agent, have the same `inputs_sha256`. That's what lets you compare a Linux build with a Windows one, or a Jenkins build with your own rebuild, even though their build numbers (and so their packages, which contain `version.json`) differ.
