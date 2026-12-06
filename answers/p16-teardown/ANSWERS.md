# Phase 16 answers

1. **`ScopeLocked`: what was deleted?** Nothing. A delete lock on one resource blocks the delete of its whole resource group; Microsoft's lock documentation says a partial deletion isn't possible. That's why one lock on the storage account protects the Key Vault and the network too, as long as they share its group.

2. **State last.** The state is Terraform's record of what it created. Every earlier step can fail (a lock, a vault holding soft-deleted backups, a timeout). If the state were already gone, Terraform would no longer know about what's left and you'd clean up by hand; with the state still there, running the script again carries on where it stopped. Nothing after the state's deletion needs it.

3. **After the purge.** Every secret: the P4 passwords, the Jenkins admin password, the agent SSH key pair and the trigger token, and every earlier version of them. Purge is permanent: no soft delete, no recovery. Combined with the deleted `p4-backups` container, the old P4 server's data is gone too, which is consistent: there'd be nothing for the old passwords to open. Phase 17 generates new secrets with `New-LabSecrets.ps1` (it only creates the missing ones, and they're all missing) and starts a new P4 server from the seed (no backup exists to restore).

4. **Why check `list-deleted` as well.** A soft-deleted vault isn't a resource in any group, so Resource Graph's `resources` table doesn't list it. It isn't billed, but it reserves the vault's globally unique name, and anyone with enough access to the subscription can recover it, secrets included, until it's purged or its retention ends. (`Test-NoBillableResources.ps1` asks the Key Vault list too, for this reason.) The two sources are also independent: Resource Graph is an index, which can lag behind the services' own lists.

5. **Outside the resource groups** (any two):
   - soft-deleted Key Vaults (until purged) and soft-deleted Log Analytics workspaces (14 days);
   - `NetworkWatcherRG` and its Network Watcher, enabled automatically when the lab's first virtual network was created;
   - Entra objects in the tenant: phase 2's optional `p4lab-operators` group;
   - resource-group budgets (whether they're removed with the group isn't documented);
   - the Recovery Services vault's soft-deleted backups: in its own group, but that group can't go for 14 days;
   - everything on your workstation: SSH key, `p4` trust and tickets, `local.auto.tfvars`, Terraform's cache.
