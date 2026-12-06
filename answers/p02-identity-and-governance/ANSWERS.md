# Phase 2 answers

1. **An existing westus2 resource under a new Deny policy.** Nothing happens to it: Deny only acts on create and update requests. It shows as **non-compliant** in the policy compliance view. Updating it later would be denied too.

2. **The inherit-tag assignment's identity.** A Modify effect changes resources on your behalf, so Azure Policy needs an identity that's allowed to write tags. Least privilege: Tag Contributor can change tags and nothing else, and only on this resource group, where the assignment applies.

3. **An Owner deletes the persist group.** It fails with `ScopeLocked`: the `CanNotDelete` lock on the storage account blocks deleting the account, so the group deletion fails too. Locks apply to Owners. Someone would have to remove the lock first, which is itself logged and (from phase 5) alerted on. That's exactly what `Remove-Lab.ps1 -Mode Full` does, deliberately.

4. **The second plan.** It proves the configuration is idempotent: applying the same code again changes nothing. A non-empty second plan means drift or a value that changes on every run, which would make every future apply noisy and risky. The script stops instead of hiding it.

5. **CanNotDelete vs ReadOnly.** `ReadOnly` would break the lab: it blocks every write to the account's configuration, including Terraform updating the firewall when your IP changes, and operations that use POST, such as listing keys. `CanNotDelete` only blocks deletion, which is all that's needed to protect the backups.
