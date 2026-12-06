# f08 · Storage: a build record was deleted

[← Phase 14 exercises](../README.md)

**Scenario.** QA can't find the provenance record for the latest build. Someone's "cleanup job" deleted it. You need it back, and you need to know who deleted it.

**You practice (AZ-104):** blob soft delete, listing and restoring deleted blobs, and finding the deleting identity in the Storage logs.

## Break it

```powershell
./phases/p14-failure-injection/f08-storage-soft-delete/inject.ps1
```

It deletes the newest `build-info.json` in the `build-metadata` container, using the Linux agent's identity, which is allowed to write build metadata.

## What you'll see

The newest `lantern-keeper/b<n>-cl<change>.json` is missing from the container listing. Nothing fails; the data is just gone, which is the most common kind of storage incident.

🔮 **Predict:** the account has blob soft delete set to 7 days. Is the blob gone, and can you see it?

## Where to look

1. **The container**, with and without deleted blobs.
2. **The Storage logs**: the `DeleteBlob` operation and its requester.
3. **The persist stack's settings** for how long deletes can be undone: [`terraform/persist/main.tf`](../../../terraform/persist/main.tf) (`delete_retention_policy`).

## Evidence to collect

```powershell
$sa = '<<YOU SUPPLY: your storage account name>>'
az storage blob list --account-name $sa --container-name build-metadata --auth-mode login --prefix lantern-keeper/ -o table
az storage blob list --account-name $sa --container-name build-metadata --auth-mode login --prefix lantern-keeper/ --include d `
    --query "[?deleted].{name:name, deleted:properties.deletedTime, daysLeft:properties.remainingRetentionDays}" -o table
```

```kusto
StorageBlobLogs
| where TimeGenerated > ago(2h)
| where OperationName == "DeleteBlob"
| project TimeGenerated, Uri, StatusText, AuthenticationType, RequesterObjectId
```

Match `RequesterObjectId` to a VM: `az vm list -g rg-p4lab-core-lab --query "[].{vm:name, id:identity.principalId}" -o table`.

## Root cause

<details>
<summary>Open once you have a theory</summary>

The agent's identity deleted the blob: it has Storage Blob Data Contributor on `build-metadata`, which includes delete. Soft delete kept it: the listing with `--include d` shows it with `deleted: true` and the days left before it's purged for good.

</details>

## Repair

```powershell
./phases/p14-failure-injection/f08-storage-soft-delete/repair.ps1
```

It undeletes the blob (`PUT ...?comp=undelete`) with the agent's identity. Your own account only has **Storage Blob Data Reader** on this storage account (enough to list, not to restore). That's why the repair uses an identity with write access. In the portal, a user with a write role would use **Undelete** on the blob.

## Verify

The first `az storage blob list` command above shows the blob again, with the same name and content.

## Explain

- Soft delete protects against deletes and overwrites for the retention period. It's not a backup: deleting the storage account deletes everything (that's what the `CanNotDelete` lock on the account is for).
- Versioning (on the Terraform state account, not this one) keeps every overwrite too. Point-in-time restore and immutable (WORM) policies go further, at a cost.
- The Storage logs answer "who": the requester's object id identifies a managed identity or user.

## Prevent

- Give delete rights only where they're needed: the agent needs to *write* build metadata, so a narrower role would be better. A custom role without `delete` is phase 15's least-privilege exercise.
- Keep the provenance record in two places: Jenkins archives `build-info.json` with every build too.
