# Phase 3 · Storage, and how secrets will flow

[Course map](../../README.md#course-map) · Previous: [Phase 2](../p02-identity-and-governance/LESSON.md) · Next: [Phase 4, network and secure access →](../p04-network-and-access/LESSON.md)

**You already know** object storage in general. **After this phase** you can explain every setting on the lab's storage account and its Key Vault, you've used soft delete to undo a delete, and you know how a password gets from your workstation to a VM without ever touching Git, Terraform or a disk.

## 1. Goal

Work with the persistent storage account that phase 2 deployed: its firewall, data-plane access, containers, lifecycle rules and soft delete. Then look at the Key Vault phase 2 also deployed, and the secrets the deploy put in it: how they got there, who can read them, and how they'll reach the VMs from phase 5. Rotation comes in phase 5, once there's a server to apply it to.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Storage | Create and configure storage accounts | `stp4lablab<suffix>`: StorageV2, LRS, Hot, TLS 1.2 |
| Storage | Configure Azure Storage firewalls and virtual networks | Deny by default; your IP; the two lab subnets through service endpoints |
| Storage | Manage access keys | Shared keys disabled: why, and what that breaks |
| Storage | Configure Azure Storage redundancy | LRS, and when you'd pay for more |
| Storage | Create and configure a container in Azure Blob Storage | `p4-backups`, `artifacts`, `build-metadata` |
| Storage | Configure soft delete for blobs and containers | 7 days; you'll undelete a blob |
| Storage | Configure blob lifecycle management; storage tiers | Expire artifacts at 14 days, metadata at 90, backups cool at 7 and expire at 30 |
| Identities and governance | Assign roles at different scopes | A data role at **container** scope |
| Networking | Configure service endpoints for Azure PaaS | `Microsoft.Storage` and `Microsoft.KeyVault` on both subnets |
| Identities and governance | Key Vault secrets and RBAC | The vault's settings, its firewall, secret names and metadata, your role at vault scope |

**Exam traps to remember**

- **Storage firewall IP rules don't apply to traffic from the same Azure region.** VMs in the region need a VNet rule (service endpoint) or a private endpoint.
- Service endpoints are configured **on the subnet**; the storage account then allows that subnet. Private endpoints are a different thing: a private IP for the account inside your VNet.
- Moving a blob to **Cool** has a 30-day minimum; deleting it earlier bills the remaining days.
- Disabling shared keys also disables **SAS tokens signed with an account key**. User delegation SAS, signed with Entra ID, still works.

## 3. Perforce concepts introduced

- **Checkpoint:** a snapshot of the P4 metadata database as one file. **Journal:** the log of every change since the last checkpoint. **Archive files:** the actual file contents. A P4 backup is a checkpoint, the rotated journal, and the archive files: what `config/p4/backup/p4-backup.sh` uploads to `p4-backups` from phase 13.

## 4. Prerequisites

Phase 2 done: the persist stack is deployed and `./scripts/Test-LabHealth.ps1` has no FAIL lines.

## 5. Estimated time

60 minutes.

## 6. Estimated Azure cost for this phase

**Under $0.01.** You upload a few kilobytes.

## 7. Files

- [`terraform/persist/main.tf`](../../terraform/persist/main.tf): the storage account, containers, lifecycle policy, lock
- [`terraform/persist/network.tf`](../../terraform/persist/network.tf): the subnets' service endpoints the firewall relies on
- [`terraform/persist/keyvault.tf`](../../terraform/persist/keyvault.tf): the vault and your role on it
- [`terraform/core/rbac.tf`](../../terraform/core/rbac.tf): from phase 5, which VM may read which secrets and containers
- [`scripts/New-LabSecrets.ps1`](../../scripts/New-LabSecrets.ps1) and [`scripts/Rotate-LabSecrets.ps1`](../../scripts/Rotate-LabSecrets.ps1)
- [`config/common/azure.sh`](../../config/common/azure.sh): how a VM reads a secret with its managed identity

## 8. Commands

Set two variables for this phase:

```powershell
$sa = az storage account list -g rg-p4lab-persist-lab --query "[0].name" -o tsv
$rg = 'rg-p4lab-persist-lab'
```

### 8.1 Read the account's settings

```powershell
az storage account show -n $sa -g $rg --query "{kind:kind, sku:sku.name, tier:accessTier, tls:minimumTlsVersion, sharedKey:allowSharedKeyAccess, publicBlob:allowBlobPublicAccess, https:enableHttpsTrafficOnly}" -o table
az storage account show -n $sa -g $rg --query networkRuleSet
az storage account management-policy show --account-name $sa -g $rg --query "policy.rules[].{rule:name, prefix:definition.filters.prefixMatch[0]}" -o table
az storage account blob-service-properties show --account-name $sa -g $rg --query "{blobSoftDelete:deleteRetentionPolicy, containerSoftDelete:containerDeleteRetentionPolicy}"
```

### 8.2 Break it: you're Owner, so you can read the blobs. Can you?

🔮 **Predict**, then run:

```powershell
az storage blob list --account-name $sa --container-name artifacts --auth-mode login -o table
```

### 8.3 A data role, at the narrowest scope that works

⚠️ **SECURITY:** this grants you write access to one container's data. Remove it in section 14, and verify with the list command there.

```powershell
$me = az ad signed-in-user show --query id -o tsv
$container = "$(az storage account show -n $sa -g $rg --query id -o tsv)/blobServices/default/containers/artifacts"
az role assignment create --assignee-object-id $me --assignee-principal-type User --role "Storage Blob Data Contributor" --scope $container
```

Role assignments take a few minutes to reach Azure Storage. Repeat 8.2 until it lists an empty container instead of failing.

### 8.4 Upload, delete, undelete

```powershell
Set-Content -Path "$env:TEMP\hello.txt" -Value "phase 3 test"
az storage blob upload --account-name $sa --container-name artifacts --name phase3/hello.txt --file "$env:TEMP\hello.txt" --auth-mode login
az storage blob delete --account-name $sa --container-name artifacts --name phase3/hello.txt --auth-mode login
```

🔮 **Predict:** is the blob gone? Then:

```powershell
az storage blob list --account-name $sa --container-name artifacts --auth-mode login --include d --query "[].{name:name, deleted:deleted, daysLeft:properties.remainingRetentionDays}" -o table
az storage blob undelete --account-name $sa --container-name artifacts --name phase3/hello.txt --auth-mode login
az storage blob list --account-name $sa --container-name artifacts --auth-mode login -o table
```

### 8.5 Watch the firewall work

Temporarily point the firewall's IP rule at a documentation-only address, then put it back with Terraform:

```powershell
$myIp = (Invoke-RestMethod https://api.ipify.org)
az storage account network-rule remove --account-name $sa -g $rg --ip-address $myIp | Out-Null
az storage blob list --account-name $sa --container-name artifacts --auth-mode login -o table      # 🔮 predict
./scripts/Update-AccessIp.ps1 -Force
```

`Update-AccessIp.ps1 -Force` re-applies the stack: the plan shows Terraform putting your address back. The firewall change can take a minute to apply in both directions.

### 8.6 The vault and its secrets

First read [`terraform/persist/keyvault.tf`](../../terraform/persist/keyvault.tf), [`scripts/New-LabSecrets.ps1`](../../scripts/New-LabSecrets.ps1) (and `Get-LabSecretCatalog` in [`scripts/lib/LabCommon.ps1`](../../scripts/lib/LabCommon.ps1)), and `kv_secret` in [`config/common/azure.sh`](../../config/common/azure.sh). Section 11 walks through them. Then:

```powershell
$kv = az keyvault list -g $rg --query "[0].name" -o tsv
az keyvault show -n $kv --query "{rbac:properties.enableRbacAuthorization, softDeleteDays:properties.softDeleteRetentionInDays, purgeProtection:properties.enablePurgeProtection, network:properties.networkAcls}"
az keyvault secret list --vault-name $kv --query "[].{name:name, type:contentType, created:attributes.created}" -o table
az role assignment list --scope (az keyvault show -n $kv --query id -o tsv) --query "[].{role:roleDefinitionName, who:principalType}" -o table
```

🔮 **Predict:** which of these commands needs a **data-plane** role, and which work with Owner alone?

None of them prints a secret's **value**. You could (`az keyvault secret show` as Secrets Officer), but the lab never needs you to, and a value printed in a terminal lands in scrollback and logs.

## 9. Expected output

- 8.1: `StorageV2`, `Standard_LRS`, `Hot`, `TLS1_2`, shared keys `false`, public blobs `false`; the network rules show `defaultAction: Deny`, one `ipRules` entry (your address) and two `virtualNetworkRules` (the subnets); three lifecycle rules; soft delete enabled for 7 days, for blobs and for containers.
- 8.2: an authorization error ("This request is not authorized to perform this operation using this permission").
- 8.4: after the delete, the plain list is empty, but the `--include d` list shows `phase3/hello.txt` with `deleted: True` and 7 days left. After `undelete`, it's back.
- 8.5: the list fails while your address is missing (an authorization failure from the firewall), and works again after `Update-AccessIp.ps1`.
- 8.6: RBAC `true`, soft delete 7 days, purge protection `false`; `networkAcls` with `defaultAction: Deny`, your address and the two subnets; eight secret names, passwords and an SSH key pair; one role assignment, **Key Vault Secrets Officer** for a `User` (you). `secret list` is the only data-plane call: it works because of that role, not because you're Owner.

## 10. Verification

You can explain, for each line of `networkRuleSet`, why it's there. Record phase 3 in [`PROGRESS.md`](../../PROGRESS.md) with the `--include d` output from 8.4.

## 11. Explanation

### The account's settings, line by line

| Setting | Value | Why |
|---|---|---|
| Redundancy | **LRS**: three copies in one datacenter | Everything here can be recreated: the game is in Git, backups are a convenience. ZRS or GRS cost more and protect against losing a zone or a region |
| Shared keys | **Off** | Every request must carry an Entra ID token, so access is per identity, audited, and revocable by removing a role. A leaked key is worthless |
| Public blobs | **Off** | No anonymous reads, ever |
| Firewall | **Deny**, except your IP and the two subnets | Your IP for `az` and Terraform; the subnets for the VMs, through **service endpoints**, because IP rules don't apply within the region |
| Soft delete | 7 days, blobs and containers | Undo mistakes (you just did) |
| Lifecycle | Artifacts expire at 14 days, metadata at 90; backups move to Cool at 7 days and expire at 30 | Storage costs stay flat however many builds you run |
| Lock | `CanNotDelete` | Phase 2 |

### Who can touch which data

No identity can write across the whole account. From phase 5:

| Identity | Role | Scope |
|---|---|---|
| `vm-p4-01` | Storage Blob Data Contributor | `p4-backups` only |
| `vm-agent-lx-01` | Storage Blob Data Contributor | `artifacts` and `build-metadata` |
| You | Storage Blob Data **Reader** | the account (download artifacts, read logs) |

The role you granted yourself in 8.3 is the only write access a human gets, and it's temporary.

### How a secret flows

1. `scripts/New-LabSecrets.ps1` generates each password on **your workstation** with the operating system's cryptographic random generator, as a SecureString.
2. It sends the value to Key Vault's REST API over HTTPS, with your Entra ID token. The value is never printed, never on a command line (where other processes could see it), never in a file, never in Terraform.
3. On the VMs, scripts ask the **instance metadata service** (169.254.169.254, reachable only from inside the VM) for a token for the VM's managed identity, and read the secret with it. The P4 VM pipes passwords to `p4` on standard input; Jenkins gets its secrets as files on RAM-backed `/run` at every start.
4. **Rotation:** `scripts/Rotate-LabSecrets.ps1` writes a new version; the old one stays as the previous version until you've applied the new one on the server.
5. **Lifetime:** the vault is in the persist stack, so it survives a session teardown. That's deliberate: the P4 backup a new session restores (phase 6) holds the users' passwords as hashes, and they must still match what's in the vault. `New-LabSecrets.ps1` only creates **missing** secrets, so a redeploy never changes a password. A vault costs nothing while idle (operations only). A full teardown deletes it and purges it from soft delete.

Key Vault uses **RBAC** (not the older access policies): you get **Key Vault Secrets Officer** to write; from phase 5 the P4 and Jenkins VMs get **Key Vault Secrets User** (read) on that vault only. Owner on the subscription doesn't include reading secrets: in RBAC mode that's a data-plane permission.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `AuthorizationPermissionMismatch` after granting the role | Role assignments take a few minutes to reach Storage | Wait 5 minutes, retry |
| `AuthorizationFailure` from every command | Your public IP changed, so the firewall blocks you | `./scripts/Update-AccessIp.ps1` |
| `KeyBasedAuthenticationNotPermitted` | A command defaulted to account keys | Add `--auth-mode login` |
| `undelete` says the blob doesn't exist | More than 7 days passed, or the name is wrong | Check `--include d` |

## 13. Checkpoint questions

1. A VM in eastus2 can't reach the storage account although its public IP is in `ipRules`. Why, and what's the fix?
2. What's the difference between a service endpoint and a private endpoint?
3. Why does turning off shared keys break account SAS but not user delegation SAS?
4. A backup moved to Cool on day 7 is deleted by the lifecycle rule on day 30. Is there an early-deletion charge?
5. Where does the P4 admin password exist, in what form, between generation and use? Where does it never exist?

Answers: [`answers/p03-storage-and-secrets/ANSWERS.md`](../../answers/p03-storage-and-secrets/ANSWERS.md).

## 14. Cleanup

Remove your temporary data role and the test blob:

```powershell
az storage blob delete --account-name $sa --container-name artifacts --name phase3/hello.txt --auth-mode login
az role assignment delete --assignee $me --role "Storage Blob Data Contributor" --scope $container
az role assignment list --assignee $me --scope $container -o table      # expect nothing
Remove-Item "$env:TEMP\hello.txt"
```

Leave the persist stack in place.
