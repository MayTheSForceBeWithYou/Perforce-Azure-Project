# Phase 1 answers

1. **Owner, but no blob access.** Owner is a control-plane role: it manages the account (create, configure, delete, list keys). Reading and writing blob data with Entra ID needs a data-plane role such as Storage Blob Data Contributor. With shared keys disabled, there's no key-based way round it either.

2. **Two applies at once.** The first takes a lease on the state blob. The second fails immediately with "Error acquiring the state lock", showing who holds the lock and since when. Nothing is interleaved. (`terraform force-unlock` exists for a lock left behind by a crashed run; never use it while the other run is alive.)

3. **The same name every time.** It's computed from the subscription id, not stored or randomized. So the script finds its own account without any state, reruns are idempotent, and anyone on the same subscription computes the same backend settings.

4. **What preflight catches early.** Unregistered resource providers; missing quota for the VM family in the region; a VM size that isn't offered or is restricted for the subscription; missing roles (Owner, or Contributor + User Access Administrator, needed for policy and role assignments); tool versions below the pinned ones.

5. **A leaked account key.** None here: `allowSharedKeyAccess` is false, so requests signed with an account key (or SAS tokens signed with one) are refused. Rotate the keys anyway, and keep shared keys off.
