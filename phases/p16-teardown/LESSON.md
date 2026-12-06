# Phase 16 · Complete teardown

[Course map](../../README.md#course-map) · Previous: [Phase 15](../p15-security-review/LESSON.md) · Next: [Phase 17, clean rebuild →](../p17-clean-rebuild/LESSON.md)

**You already know** the session teardown: core goes, persist and state stay. **After this phase** you've removed *everything* the lab ever created, including the parts built to survive (the locked storage account, the Key Vault, the Terraform state), and proved with three independent sources that nothing billable is left: Resource Graph, the CLI's own lists, and three days later, Cost Management.

## 1. Goal

Tear the whole lab down, deliberately get past every safeguard that was put there to stop an accidental teardown, and prove the subscription is back where it started.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Identities and governance | Manage resource groups | 8.3–8.4: deleting groups, and what deleting a group does and doesn't delete |
| Identities and governance | Configure resource locks | 8.4: the `CanNotDelete` lock stops the delete until it's removed |
| Identities and governance | Manage costs by using alerts, budgets, and Azure Advisor recommendations | 8.1 (Advisor), 8.6 (Cost analysis, three days later) |
| Identities and governance | Interpret access assignments | 8.5: no role assignment is left pointing at the lab |

**Exam traps to remember**

- **Deleting a resource group deletes everything in it**, and a **delete lock on any resource in it** blocks the whole operation: there's no partial delete. Locks are inherited downward, so a lock on the group protects every resource in it, even ones added later ([verified facts](../../reference/verified-facts.md#azure-behavior)).
- Removing a lock needs `Microsoft.Authorization/locks/*`: **Owner** and **User Access Administrator** have it. **Contributor** doesn't: its definition excludes `Microsoft.Authorization/*/Delete`.
- **Soft delete outlives the resource group.** A deleted Key Vault stays recoverable (and keeps its name reserved) until purged or expired; a deleted Log Analytics workspace stays recoverable for 14 days. Neither lives in a resource group any more.
- **Some things the lab caused aren't in its resource groups**: Network Watcher is enabled automatically in a region when a virtual network is created there ([verified facts](../../reference/verified-facts.md#azure-behavior)), and Entra objects (groups, users) belong to the tenant, not to any resource group.

## 3. Perforce concepts introduced

None new. One consequence to understand: a full teardown deletes `p4-backups`, so **the depot's history is gone**. Phase 17's rebuild starts a new server from the seed in Git, at changelist 1.

## 4. Prerequisites

- Phases 14 and 15 finished, or at least every fault repaired (an injected fault doesn't stop a teardown, but you'd lose the chance to finish it).
- If you did the optional **Azure Backup** exercise in phase 13: its step 6 (stop protection, delete the backup data), at least 14 days ago. If it was less than 14 days ago, go ahead anyway: 8.4 reports `rg-p4lab-backup-lab` and carries on, and you finish it later (section 14).
- Your `PROGRESS.md` up to date: after this phase, the evidence in Azure (logs, build records, backups) is gone.

## 5. Estimated time

45 minutes, plus five minutes three days later for 8.6.

## 6. Estimated Azure cost for this phase

The teardown itself runs for a few minutes, so whatever is still deployed is billed for those minutes. If core is running at the start, $0.154 per hour of it. Afterwards: **$0**.

## 7. Files

- [`scripts/Remove-Lab.ps1`](../../scripts/Remove-Lab.ps1): `-Mode Full`
- [`scripts/Test-NoBillableResources.ps1`](../../scripts/Test-NoBillableResources.ps1): the proof, without `-AllowPersistent`
- [The teardown checklist](../../reference/teardown-checklist.md): the same steps as a list to tick, for any future teardown

## 8. Commands

### 8.1 Before you start: what exists, and what Advisor says

If core is still running, look at Advisor's cost recommendations first: this is the last chance to see what Azure thinks of the design.

```powershell
az advisor recommendation list --category Cost --query "[].{impact:impact, problem:shortDescription.problem, resource:impactedValue}" -o table
az group list --query "[?starts_with(name, 'rg-p4lab-')].{name:name, location:location}" -o table
az resource list --tag project=p4lab --query "[].{name:name, type:type, group:resourceGroup}" -o table
az lock list --query "[].{name:name, level:level, scope:id}" -o table
```

> ❓ Advisor builds its recommendations from usage over days, and a lab that runs a few hours at a time may get none. An empty list is a valid result: record it.

🔮 **Predict:** how many resource groups, and which lock or locks?

### 8.2 Rehearse

```powershell
./scripts/Remove-Lab.ps1 -Mode Full -WhatIf
```

It lists each step (terraform destroy of core, each group, each soft-deleted vault to purge, the state group) and changes nothing.

### 8.3 Optional: watch a safeguard work

Try to delete the persist group the way someone would by accident:

```powershell
az group delete -n rg-p4lab-persist-lab --yes
```

🔮 **Predict** whether it deletes anything at all.

> Expected: it fails with `ScopeLocked`, and **nothing** in the group is deleted: not the Key Vault, not the network. A lock on one resource blocks the whole group delete; Microsoft's lock page says a partial deletion isn't possible. Check: `az resource list -g rg-p4lab-persist-lab -o table`.

### 8.4 Tear it all down

> ⚠️ **SECURITY / DESTRUCTIVE.** This removes the `CanNotDelete` lock (an Owner-level action) and then deletes the P4 backups, the build artifacts, every secret and the Terraform state. None of it can be recovered once the vault is purged. Verify the lock is gone afterwards with `az lock list -o table` (empty).

```powershell
./scripts/Remove-Lab.ps1 -Mode Full
```

Answer each confirmation after reading it. In order, the script:

1. runs `terraform destroy` on core (if it's deployed): no P4 backup first, unlike a session teardown, because the backups are about to be deleted too;
2. for each remaining `rg-p4lab-*` group except state: removes its locks, deletes it;
3. purges every soft-deleted `kv-p4lab-*` vault;
4. deletes `rg-p4lab-tfstate` and the local `terraform/.state-backend.hcl`;
5. runs `Test-NoBillableResources.ps1`, allowing nothing.

Record how long it took.

### 8.5 Prove it, three independent ways

The script's own check (step 5 above) uses Resource Graph. Check again with the plain lists, which come from each service rather than from Resource Graph's index:

```powershell
./scripts/Test-NoBillableResources.ps1
az group list --query "[?starts_with(name, 'rg-p4lab-')].name" -o tsv
az keyvault list-deleted --resource-type vault --query "[?starts_with(name, 'kv-p4lab-')].name" -o tsv
az monitor log-analytics workspace list-deleted-workspaces --query "[?starts_with(name, 'log-p4lab-')].name" -o tsv
az role assignment list --all --query "[?contains(scope, 'p4lab')].{role:roleDefinitionName, scope:scope}" -o table
az ad group list --filter "startswith(displayName, 'p4lab')" --query "[].displayName" -o tsv
az group list --query "[?name=='NetworkWatcherRG'].{name:name, tags:tags}" -o table
```

Then in the portal: **Cost Management → Budgets** (scope: your subscription), and look for `budget-p4lab-*`.

> ❓ Microsoft's pages don't say whether a budget scoped to a resource group is deleted with the group. Record what you see. A leftover budget costs nothing; delete it in the portal if it's there.

### 8.6 Three days later: the bill

**Cost Management → Cost analysis**, scope your subscription, **Group by: Resource group**, the last 7 days. Cost data arrives 8–24 hours late on EA and MCA subscriptions, and up to 72 hours late on pay-as-you-go ([verified facts](../../reference/verified-facts.md#azure-behavior)), so look three days after the teardown.

Expected: charges for `rg-p4lab-*` groups up to the teardown day, and **nothing after it**. Write the total for the whole course in `PROGRESS.md`.

## 9. Expected output

- 8.1: three groups (`rg-p4lab-core-lab` if a session is running, `rg-p4lab-persist-lab`, `rg-p4lab-tfstate`), plus `rg-p4lab-backup-lab` if the optional Azure Backup group is still waiting out its 14 days. One lock: `CanNotDelete` on the persist storage account.
- 8.4: `Removed lock …`, `Deleted rg-p4lab-persist-lab`, `Purge soft-deleted Key Vault kv-p4lab-lab-…`, `Delete resource group rg-p4lab-tfstate`, then `Clean: nothing from the lab is left in subscription '…' (nothing allowed).`

  The check may say `Resource Graph still lists N item(s)…` for a minute or two first: it's an index, updated shortly after a change, not the resources themselves.

- 8.5: every command prints nothing, except `NetworkWatcherRG` (if it's there) and possibly a soft-deleted workspace reported as a WARN (not billed, gone after 14 days).

> ❓ The full teardown hasn't been run against Azure by the author yet. How long Resource Graph takes to stop listing deleted resources is in [verified facts](../../reference/verified-facts.md) as unconfirmed: write down what you see.

## 10. Verification

- `Test-NoBillableResources.ps1` (without `-AllowPersistent`) prints `Clean`.
- `az keyvault list-deleted` lists no `kv-p4lab-*` vault.
- Three days later, Cost analysis shows no charges after the teardown day.
- `PROGRESS.md`: the teardown time, what 8.5 showed, and the course total.

## 11. Explanation

### Every safeguard, and how the full teardown gets past it

| Safeguard | Stops | Full teardown |
|---|---|---|
| `prevent_destroy` on the persist storage account | `terraform destroy` of persist | Doesn't use Terraform for persist: deletes the group with the CLI |
| `CanNotDelete` lock | Any delete, from anyone, any tool | Removes the lock first (needs Owner or User Access Administrator) |
| Key Vault soft delete (7 days) | Losing secrets to a mistaken delete | Purges the deleted vault (needs purge permission, which Owner has; impossible if purge protection were on) |
| Blob soft delete and versioning | Losing a blob, or a state file | Irrelevant once the account itself is deleted: soft delete protects blobs, not the account |
| Confirmation prompts (`ConfirmImpact = 'High'`) | A slip of the keyboard | You answer each one |

Each layer stops a different mistake. The full teardown removes them one at a time, on purpose, with a prompt for each, which is exactly what makes it hard to do by accident.

### Why state goes last

Terraform's state is the record of what it created. If it's deleted first and a later step fails, Terraform no longer knows about whatever is left, and you clean it up by hand. Deleted last, it's still there if something before it fails, and running the script again carries on where it stopped.

### What the lab caused that isn't in its groups

- **Network Watcher**: Azure turns it on in a region when the first virtual network is created there. Microsoft says the automatic enablement doesn't change your charges, and the pricing page lists charges per feature only (flow logs, Connection Monitor, diagnostic tools). It may also serve other networks in the subscription, so the lab leaves it alone. Delete `NetworkWatcherRG` yourself only if nothing else in the subscription uses that region.
- **Entra objects** from phase 2's optional group: in the tenant, untouched by resource group deletes.
- **Things on your workstation**: the SSH key, `p4.exe` and its trust and ticket files, `local.auto.tfvars` (your email, IP and SSH public key: not secret), Terraform's provider cache. None of it costs money. Phase 17 reuses the SSH key.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `Couldn't delete rg-p4lab-backup-lab` | The Recovery Services vault still holds soft-deleted backups (14 days) | Expected: finish phase 13's 8.7 step 6 after the 14 days, then `az group delete -n rg-p4lab-backup-lab` |
| `ScopeLocked` from the script | The lock came back (a lock you added by hand elsewhere), or you lack `locks/delete` | `az lock list -o table`; you need Owner or User Access Administrator |
| `terraform destroy: core` fails in Full mode | State lock, or a resource changed by hand | Full mode carries on and deletes the group with the CLI; read the warning |
| Purge fails: `operation not allowed` | Purge protection was turned on (not the lab's default) | It can't be purged: the vault is deleted for good when its retention ends, and its name stays reserved until then. Phase 17 then needs another environment name |
| `Resource Graph still lists…` after 3 minutes | The index lags behind the deletes | Run `Test-NoBillableResources.ps1 -WaitSeconds 600` |
| A `log-p4lab-*` workspace WARN | Soft-deleted workspace | Not billed; removed after 14 days |

## 13. Checkpoint questions

1. `az group delete` on the persist group failed with `ScopeLocked`. Which resources in the group were deleted?
2. Why does a full teardown delete the Terraform state group last?
3. You purged the Key Vault. What exactly can't be recovered now, and what does phase 17 have to do because of it?
4. Resource Graph says the subscription is clean. Why check `az keyvault list-deleted` as well?
5. Name two things the lab created or caused that a resource group delete never removes.

Answers: [`answers/p16-teardown/ANSWERS.md`](../../answers/p16-teardown/ANSWERS.md).

## 14. Cleanup

This phase *is* the cleanup. Two follow-ups:

- If `rg-p4lab-backup-lab` was reported: put a date 15 days after phase 13's step 6 in your calendar, then finish that step and delete the group, and run `./scripts/Test-NoBillableResources.ps1` again.
- In three days: 8.6.
