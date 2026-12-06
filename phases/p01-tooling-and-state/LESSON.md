# Phase 1 · Tooling, preflight and Terraform remote state

[Course map](../../README.md#course-map) · Previous: [Phase 0](../p00-orientation/LESSON.md) · Next: [Phase 2, identity and governance →](../p02-identity-and-governance/LESSON.md)

**You already know** Terraform's basics, Git and PowerShell. **After this phase** your workstation is ready, the lab's SSH key exists, and Terraform has a remote state store in Azure that only Entra ID identities can read.

## 1. Goal

Install and check the tools, sign in to Azure, and create the one piece of infrastructure Terraform can't create for itself: the storage account that holds its state.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Identities and governance | Manage subscriptions | Resource provider registration, quotas, VM size availability (preflight) |
| Identities and governance | Manage resource groups | `rg-p4lab-tfstate` |
| Storage | Create and configure storage accounts | The state account: LRS, TLS 1.2, no public blobs, **shared keys disabled** |
| Storage | Create and configure a container in Azure Blob Storage | `tfstate` |
| Storage | Configure blob versioning; soft delete | Every state write is a version; deletes can be undone for 7 days |
| Identities and governance | Manage built-in Azure roles | Storage Blob Data Contributor, because Owner doesn't include blob data |

**Exam traps to remember**

- **Owner on the subscription can't read blobs** when shared keys are off. Data access is a separate set of roles (Storage Blob Data Reader/Contributor/Owner).
- A **resource provider** must be registered before you can create its resources; registration is per subscription.
- **Quotas are per region and per VM family.** A size can be offered in a region and still fail with a quota of 0.

## 3. Perforce concepts introduced

None yet. The SSH key you create here is how you'll administer the P4 server from phase 5.

## 4. Prerequisites

- Phase 0 read.
- Owner on the subscription you'll use.

## 5. Estimated time

45–75 minutes, most of it installing tools.

## 6. Estimated Azure cost for this phase

The state account holds a few kilobytes: **well under $0.01 a month**. Nothing else is created.

## 7. Files created or used

- [`scripts/Test-Preflight.ps1`](../../scripts/Test-Preflight.ps1): checks tools, sign-in, roles, providers, VM size and quota
- [`scripts/Initialize-TfState.ps1`](../../scripts/Initialize-TfState.ps1): creates the state resource group, account and container
- [`scripts/lib/LabCommon.ps1`](../../scripts/lib/LabCommon.ps1): shared helpers (how names are derived from the subscription id)
- `terraform/.state-backend.hcl`: **created** by Initialize-TfState, gitignored, read by every `terraform init`
- `~/.ssh/p4lab_ed25519` and `.pub`: **created** by you
- [`.gitignore`](../../.gitignore): why state, plans, tfvars with your values and keys never reach Git
- [`tests/`](../../tests/README.md): the offline test suite

## 8. Commands

### 8.1 Install the tools

```powershell
winget install Microsoft.PowerShell
winget install Microsoft.AzureCLI
winget install Hashicorp.Terraform
winget install Git.Git
winget install Microsoft.VisualStudioCode
winget install Python.Python.3.13
winget install TerraformLinters.tflint
winget install koalaman.shellcheck
Install-Module Pester -MinimumVersion 5.0 -Scope CurrentUser
Install-Module PSScriptAnalyzer -Scope CurrentUser
az extension add --name resource-graph
```

Open a **new** terminal afterwards so the updated `PATH` takes effect. The last five are for linting and tests; the lab runs without them, but you'll want them before changing anything. Check the versions against [What you need](../../README.md#what-you-need).

### 8.2 Create the lab SSH key

```powershell
ssh-keygen -t ed25519 -f "$HOME/.ssh/p4lab_ed25519" -C p4lab
```

Give it a passphrase. The lab's scripts log in non-interactively, so load the key into the Windows SSH agent once per session:

```powershell
Get-Service ssh-agent | Set-Service -StartupType Manual   # once, in an elevated terminal
Start-Service ssh-agent
ssh-add "$HOME/.ssh/p4lab_ed25519"
```

⚠️ **SECURITY:** only the public half (`.pub`) ever leaves your machine; Terraform puts it on the VMs. Verify the private key is readable only by you: `icacls "$HOME\.ssh\p4lab_ed25519"`.

### 8.3 Sign in and choose the subscription

```powershell
az login
az account list -o table
az account set --subscription "<<YOU SUPPLY: your subscription name>>"
```

### 8.4 Preflight

🔮 **Predict:** which check do you expect to fail or warn on a fresh subscription?

```powershell
./scripts/Test-Preflight.ps1
./scripts/Test-Preflight.ps1 -RegisterProviders     # only if it reports unregistered providers
```

### 8.5 Create the Terraform state store

Look first, then do it:

```powershell
./scripts/Initialize-TfState.ps1 -WhatIf
./scripts/Initialize-TfState.ps1
```

🔮 **Predict:** the script creates a role assignment for you. You're Owner. Why would you need another role on an account in your own subscription?

### 8.6 Run the offline tests

```powershell
Invoke-Pester ./tests
```

The first run downloads the Terraform providers, so it takes a few minutes. These tests never touch Azure: Terraform runs with a mocked provider.

## 9. Expected output

Preflight prints one line per check and a summary, for example:

```text
PASS  PowerShell  (7.4.x)
PASS  Terraform  (1.17.x)
PASS  Azure sign-in  (you@example.com -> subscription 'My lab')
PASS  Roles on the subscription  (Owner)
PASS  VM size Standard_B2s in eastus2  (available (quota family: standardBSFamily))
PASS  Quota: Total Regional vCPUs in eastus2  (10 free of 10, need 6)
PASS  Quota: standardBSFamily vCPUs in eastus2  (10 free of 10, need 6)

0 failed, 0 warnings, … passed.
```

`Initialize-TfState.ps1` ends with:

```text
Container tfstate is ready.
Wrote C:\…\terraform\.state-backend.hcl
```

and the Pester run ends with `Tests Passed: …, Failed: 0`.

## 10. Verification

```powershell
$sa = (Get-Content terraform/.state-backend.hcl | Select-String 'storage_account_name').ToString().Split('"')[1]
az storage account show -g rg-p4lab-tfstate -n $sa --query "{sharedKey:allowSharedKeyAccess, publicBlob:allowBlobPublicAccess, tls:minimumTlsVersion}" -o table
az storage account blob-service-properties show -g rg-p4lab-tfstate --account-name $sa --query "{versioning:isVersioningEnabled, softDeleteDays:deleteRetentionPolicy.days}" -o table
az role assignment list --scope (az storage account show -g rg-p4lab-tfstate -n $sa --query id -o tsv) --query "[].roleDefinitionName" -o tsv
```

Expect shared keys `False`, public blobs `False`, `TLS1_2`, versioning `True`, soft delete `7`, and `Storage Blob Data Contributor`.

**Break it:** try to list the container with an account key instead of your identity.

```powershell
az storage blob list --account-name $sa --container-name tfstate --auth-mode key -o table
```

✅ **Explain:** it fails with a `KeyBasedAuthenticationNotPermitted` error: shared keys are disabled, so a leaked key would be useless. `--auth-mode login` works, because you have the data role.

Record phase 1 in [`PROGRESS.md`](../../PROGRESS.md) with the account name and the verification output (not your subscription id).

## 11. Explanation

### Why the state store isn't Terraform

Terraform keeps its state in Blob storage, but it can't create the account that holds its own state: the backend has to exist before `terraform init`. So one small script does it with the Azure CLI, idempotently: run it again and it only re-applies settings. It's the only infrastructure in the lab that isn't Terraform.

### Why the name is derived, not random

Storage account names are global. `stp4labtf` plus the first 8 hex characters of SHA-256 of your subscription id gives a name that's unique to you, and the *same* name every time, so the script needs no state to find its own account. Terraform uses the same rule for the other global names (`Get-LabSuffix` in [`LabCommon.ps1`](../../scripts/lib/LabCommon.ps1)).

### Locking, versioning, soft delete

- **Locking:** the azurerm backend takes a **blob lease** on the state file while a command runs, so two applies can't interleave. You'll break this on purpose in phase 2.
- **Versioning:** every state write keeps the previous version. A bad apply can be rolled back by promoting an older version.
- **Soft delete:** a deleted state blob can be undeleted for 7 days.

### Why state is sensitive

State holds every attribute of every resource, including values Terraform marks sensitive. This lab keeps secrets out of Terraform entirely ([architecture](../../reference/architecture.md#choices-worth-knowing)), but treat state as secret anyway: only Entra ID identities with a data role can read it, and `terraform/.state-backend.hcl` and `*.tfstate` are in `.gitignore`.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Preflight: `Quota: … 0 free of 0` | The VM family has no quota in that region (common for newer families) | The lab defaults to Standard_B2s for this reason. Request quota in the portal (Quotas), or pick another region with `-Region` |
| Preflight: resource providers not registered | New subscription | `./scripts/Test-Preflight.ps1 -RegisterProviders`, wait a few minutes, rerun |
| Initialize-TfState: "Storage account name … isn't available" | The name was deleted recently, or taken elsewhere | Wait and rerun; deleted account names can be held for a while |
| Initialize-TfState: "Waiting for the role assignment to take effect…" for minutes | Role assignments take a few minutes to propagate | It retries for 5 minutes; if it gives up, run it again |
| `ssh-add`: "Could not open a connection to your authentication agent" | The ssh-agent service isn't running | Section 8.2 |

## 13. Checkpoint questions

1. You're Owner on the subscription. Why couldn't you write the `tfstate` container until the script granted another role?
2. What would happen if two people ran `terraform apply` on the same stack at once with this backend?
3. Why is the state account's name the same every time you run the script, and why does that matter?
4. Name two things preflight checks that `terraform plan` wouldn't tell you until `apply` fails.
5. A teammate pastes an account key into a chat. How much damage can it do here, and why?

Answers: [`answers/p01-tooling-and-state/ANSWERS.md`](../../answers/p01-tooling-and-state/ANSWERS.md).

## 14. Cleanup

Leave the state account: every later phase needs it, and it costs fractions of a cent a month. It's deleted last by `scripts/Remove-Lab.ps1 -Mode Full` at the end of the course. Stop the SSH agent if you like: `Stop-Service ssh-agent`.
