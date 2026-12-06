# f05 · Artifact upload: the agent lost its storage role

[← Phase 14 exercises](../README.md)

**Scenario.** An "unused permissions" cleanup removed a role assignment from the build agent's managed identity. Builds still compile and pass their tests, then fail at the very end.

**You practice (AZ-104):** Azure RBAC for data (Storage Blob Data roles, container scope), Storage diagnostic logs in Log Analytics, the Activity Log, and repairing drift with Terraform.

## Break it

```powershell
./phases/p14-failure-injection/f05-artifact-upload/inject.ps1
```

It deletes the Linux agent identity's **Storage Blob Data Contributor** assignment on the `artifacts` container. Role changes take a few minutes to reach Azure Storage, so wait about 5 minutes, then start a build:

```powershell
./phases/p14-failure-injection/Start-LabBuild.ps1
```

## What you'll see

Sync, build and tests succeed. The build still ends **FAILURE**, in the post-build publish step, where `tools/publish.py` prints a line starting `publish failed:` with the package's blob URL and an **HTTP Error 403** from Azure Storage. The build's `build-info.json` says `SUCCESS`: the *build* worked, the *publish* didn't.

🔮 **Predict:** the metadata upload goes to a different container (`build-metadata`). Will it succeed or fail? Check your answer in the logs below.

## Where to look

1. **The console**: which step, and which HTTP status.
2. **The Storage logs** in Log Analytics: who was refused, on which blob, and why.
3. **The identity's role assignments**: what may it do, and where?
4. **The Activity Log**: who changed the role assignments, and when?

## Evidence to collect

```powershell
# The agent identity's roles (principal id from: az vm show -g <core RG> -n vm-agent-lx-01 --query identity.principalId -o tsv)
az role assignment list --assignee <<YOU SUPPLY: agent principal id>> --all -o table

# Who deleted a role assignment in the last 2 hours
az monitor activity-log list --offset 2h --query "[?operationName.value=='Microsoft.Authorization/roleAssignments/delete'].{when:eventTimestamp, who:caller, status:status.value}" -o table
```

In the Log Analytics workspace (`log-p4lab-lab`), **Logs**:

```kusto
StorageBlobLogs
| where TimeGenerated > ago(2h)
| where toint(StatusCode) == 403
| project TimeGenerated, OperationName, StatusText, Uri, AuthenticationType, RequesterObjectId
```

`RequesterObjectId` is the agent's principal id. Storage logs reach the workspace a few minutes late.

## Root cause

<details>
<summary>Open once you have a theory</summary>

The agent identity has no data role on `artifacts` any more, so its `PUT` of the zip is refused (`AuthorizationPermissionMismatch`). Its role on `build-metadata` is a separate assignment and still exists, so the metadata upload is fine. Subscription Owner or Contributor wouldn't help: those are control-plane roles and don't include reading or writing blob data.

</details>

## Repair

```powershell
./phases/p14-failure-injection/f05-artifact-upload/repair.ps1
```

It re-applies the core Terraform stack. **Read the plan before you confirm**: it should *create* exactly one `azurerm_role_assignment` and change nothing else. Terraform's state still records the assignment, Azure no longer has it, and Terraform puts reality back. Wait about 5 minutes, then `Start-LabBuild.ps1` again.

## Verify

- The build succeeds, including publish.
- `az storage blob list --account-name <storage account> --container-name artifacts --auth-mode login -o table` shows the new package.

## Explain

- Data-plane roles (Storage Blob Data *, Key Vault Secrets *) are separate from control-plane roles (Owner, Contributor). The lab scopes each identity's role to one container: that's why one upload failed and the other didn't.
- Changing infrastructure outside Terraform creates **drift**. `terraform plan` is how you see it, and `apply` is how you reverse it.

## Prevent

- Change role assignments only in `terraform/core/rbac.tf`.
- An Activity Log alert on `roleAssignments/delete` (like the lab's alert on lock deletion) tells you the moment it happens.
