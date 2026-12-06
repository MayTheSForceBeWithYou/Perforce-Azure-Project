# Phase 2 · Identity and governance: resource groups, tags, policy, locks and budgets

[Course map](../../README.md#course-map) · Previous: [Phase 1](../p01-tooling-and-state/LESSON.md) · Next: [Phase 3, storage and secrets →](../p03-storage-and-secrets/LESSON.md)

**You already know** what RBAC is in general. **After this phase** the persistent half of the lab exists, and you've watched Azure Policy refuse a resource, a lock refuse a delete, and Terraform refuse to run twice at once.

## 1. Goal

Deploy the **persist** stack with Terraform, the first real `plan` → review → `apply`, and use its governance: tags, two kinds of policy, a delete lock, a budget, and role assignments at different scopes. The stack also creates the lab's Key Vault, and the deploy fills it with generated secrets; phase 3 explains both.

## 2. AZ-104 objectives practiced

| Domain | Objective | Here |
|---|---|---|
| Identities and governance | Manage resource groups | `rg-p4lab-persist-lab` |
| Identities and governance | Apply and manage tags on resources | Tags on the group, inherited by resources through policy |
| Identities and governance | Implement and manage Azure Policy | **Deny** (allowed locations) and **Modify** (inherit a tag) |
| Identities and governance | Configure resource locks | `CanNotDelete` on the storage account |
| Identities and governance | Manage costs by using alerts, budgets | `budget-p4lab-persist-lab` |
| Identities and governance | Assign roles at different scopes | Tag Contributor for the policy's managed identity, at resource-group scope; Key Vault Secrets Officer for you, at vault scope |
| Identities and governance | Create users and groups (optional) | Section 8.7: an Entra group with a role |

**Exam traps to remember**

- A **Deny** policy refuses new non-compliant resources; it doesn't touch existing ones. A **Modify** policy fixes new resources as they're created, but existing ones need a **remediation task**.
- Modify (and DeployIfNotExists) assignments need a **managed identity** with a role that can make the change.
- **Locks apply to everyone, Owners included.** `CanNotDelete` allows changes but not deletion; `ReadOnly` blocks changes too, which can break things in surprising ways (listing storage keys is a POST, for example).
- Locks are inherited downwards: a lock on a resource group protects everything in it.

## 3. Perforce concepts introduced

None yet. The persist stack's storage account will hold P4's checkpoints from phase 13.

## 4. Prerequisites

- Phase 1 done: `terraform/.state-backend.hcl` exists and preflight passes.
- An email address for budget alerts.

## 5. Estimated time

60–90 minutes.

## 6. Estimated Azure cost for this phase

**Near $0.** Everything in the persist stack is free except the storage account, which holds nothing yet, and Key Vault operations (fractions of a cent; a Standard vault has no hourly or monthly charge). Budgets, policies, locks, VNets, NSGs and ASGs are free.

## 7. Files

- [`terraform/persist/main.tf`](../../terraform/persist/main.tf): resource group, storage, lock, budget, policies, role assignments
- [`terraform/persist/network.tf`](../../terraform/persist/network.tf): the VNet skeleton (phase 4 explains it)
- [`terraform/persist/keyvault.tf`](../../terraform/persist/keyvault.tf): the vault and your role on it (phase 3 explains it)
- [`terraform/persist/variables.tf`](../../terraform/persist/variables.tf) and [`lab.tfvars`](../../terraform/persist/lab.tfvars): inputs, with validation
- `terraform/persist/local.auto.tfvars`: **created** by the deploy script with your email and IP; gitignored. The template is [`local.auto.tfvars.example`](../../terraform/persist/local.auto.tfvars.example)
- [`terraform/persist/tests/persist.tftest.hcl`](../../terraform/persist/tests/persist.tftest.hcl): what the offline tests assert
- [`scripts/Deploy-Lab.ps1`](../../scripts/Deploy-Lab.ps1): the one deploy command, and [`scripts/New-LabSecrets.ps1`](../../scripts/New-LabSecrets.ps1), which it runs after the apply

## 8. Commands

### 8.1 Read the plan before you make it

Open `terraform/persist/main.tf`. 🔮 **Predict:** how many resources will `terraform plan` add? Count the `resource` blocks, remembering that `for_each` makes one per key, and include `network.tf`.

### 8.2 Deploy the persist stack

```powershell
$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
./scripts/Deploy-Lab.ps1 -Stack persist -AlertEmail <<YOU SUPPLY: your email address>>
```

The script runs preflight, re-checks the state store, writes your email and public IP into `terraform/persist/local.auto.tfvars`, then `init`, `fmt -check`, `validate` and `plan`. **Read the plan.** It asks before applying:

```text
Confirm
Are you sure you want to perform this action?
Performing the operation "terraform apply the plan shown above" on target "stack 'persist'".
[Y] Yes  [A] Yes to All  [N] No  [L] No to All  [S] Suspend  [?] Help (default is "Y"):
```

After the apply and a second plan, it runs `New-LabSecrets.ps1`, which generates every lab password and the agent SSH key on your workstation and writes them straight to the vault.

⚠️ **SECURITY:** this plan creates role assignments (Tag Contributor for two policy identities, on this resource group only; **Key Vault Secrets Officer for you**, on the vault only) and firewall rules that admit your public IP to the storage account and the vault. Verify after the apply with `az role assignment list -g rg-p4lab-persist-lab -o table`, `az storage account show -n <account> --query networkRuleSet` and `az keyvault network-rule list --name <vault>`.

### 8.3 Look at what you built

```powershell
az group show -n rg-p4lab-persist-lab --query tags
az policy assignment list -g rg-p4lab-persist-lab --query "[].{name:name, effect:displayName}" -o table
az lock list -g rg-p4lab-persist-lab -o table
az consumption budget list --resource-group rg-p4lab-persist-lab --query "[].{name:name, amount:amount}" -o table
az role assignment list -g rg-p4lab-persist-lab --query "[].{role:roleDefinitionName, who:principalType, scope:scope}" -o table
terraform -chdir=terraform/persist state list
```

### 8.4 Break it: a policy says no

🔮 **Predict:** what happens when you create a (free) NSG in another region in this resource group?

```powershell
az network nsg create -g rg-p4lab-persist-lab -n nsg-policy-test --location westus2
```

Then create one in the allowed region with **no tags**, and look at its tags:

```powershell
az network nsg create -g rg-p4lab-persist-lab -n nsg-policy-test --location eastus2
az network nsg show -g rg-p4lab-persist-lab -n nsg-policy-test --query tags
```

A new policy assignment can take a while to take effect. If the first command succeeds, delete that NSG, wait 15 minutes, and try again.

### 8.5 Break it: a lock says no

Practice on a throwaway resource, never on the backups:

```powershell
az lock create -n lock-test --lock-type CanNotDelete -g rg-p4lab-persist-lab --resource-name nsg-policy-test --resource-type Microsoft.Network/networkSecurityGroups
az network nsg delete -g rg-p4lab-persist-lab -n nsg-policy-test          # 🔮 predict first
az lock delete -n lock-test -g rg-p4lab-persist-lab --resource-name nsg-policy-test --resource-type Microsoft.Network/networkSecurityGroups
az network nsg delete -g rg-p4lab-persist-lab -n nsg-policy-test
```

### 8.6 Break it: two Terraform runs at once

In terminal **A**, start an apply and leave it waiting at its prompt:

```powershell
$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
terraform -chdir=terraform/persist apply -var-file=lab.tfvars
```

In terminal **B**, while A waits:

```powershell
$env:ARM_SUBSCRIPTION_ID = az account show --query id -o tsv
terraform -chdir=terraform/persist plan -var-file=lab.tfvars
```

Then answer `no` in terminal A.

### 8.7 Optional: an Entra group with a role

If your directory lets you create groups:

```powershell
az ad group create --display-name p4lab-operators --mail-nickname p4lab-operators
az ad group member add --group p4lab-operators --member-id (az ad signed-in-user show --query id -o tsv)
az role assignment create --assignee-object-id (az ad group show -g p4lab-operators --query id -o tsv) --assignee-principal-type Group --role Reader -g rg-p4lab-persist-lab
az role assignment list -g rg-p4lab-persist-lab --query "[?principalType=='Group']" -o table
```

⚠️ **SECURITY:** this grants Reader on the resource group to everyone in the group. Remove it in section 14.

## 9. Expected output

- The plan ends with `Plan: 25 to add, 0 to change, 0 to destroy.`
- The secrets step prints one line per secret with the action `created`. Run the deploy again and every line says `kept (already exists)`: secrets are only ever created when missing.
- After the apply, the second plan prints `No changes. Your infrastructure matches the configuration.`: the deploy script fails if it doesn't, because a configuration that changes something on every run isn't idempotent.
- The health check passes the persist checks and warns `Core resource group … not found: normal between sessions`.
- 8.4: the westus2 create fails with `RequestDisallowedByPolicy` and the lab's message *"The p4lab resource groups only allow resources in eastus2."*; the eastus2 NSG gets `project` and `environment` tags it wasn't given.
- 8.5: the first delete fails with `ScopeLocked`; after removing the lock it succeeds.
- 8.6: terminal B fails with `Error acquiring the state lock` and shows who holds the lock.

## 10. Verification

```powershell
./scripts/Test-LabHealth.ps1
az policy state summarize -g rg-p4lab-persist-lab --query "results.nonCompliantResources"
```

Health has no FAIL lines. Policy compliance is evaluated in the background, so a fresh group can show nothing for a while.

Record phase 2 in [`PROGRESS.md`](../../PROGRESS.md) with the policy error text from 8.4 as evidence.

## 11. Explanation

### Plan, review, apply, plan again

`Deploy-Lab.ps1` saves the plan to a file and applies exactly that file, so nothing changes between what you reviewed and what runs. The second plan proves idempotency. The budget's start date is the only value that would drift (it's computed from today), and the code tells Terraform to ignore later changes to it.

### Two kinds of policy

- **Allowed locations (Deny):** Azure Resource Manager refuses the request before anything is created. That's why the error comes back instantly.
- **Inherit a tag from the resource group (Modify):** the request is changed on the way in. To change resources it needs an identity, so each assignment has a system-assigned managed identity with **Tag Contributor** on this group, and nothing more. Resources that existed before the assignment aren't changed until you run a remediation task.

### Why the lock is on the account, not the group

A lock on the resource group would also block deleting *anything* in it, including the policy and role assignments Terraform manages there: every `terraform apply` that replaced one would fail. A lock on the storage account protects exactly what matters (the backups) and nothing else. Terraform's `prevent_destroy` on the same account stops `terraform destroy`; the lock stops everything else, from the portal to `az group delete`.

### Budgets

The persist budget is $2 a month; core gets its own, $20, in phase 5. Both email at 80% of actual and 100% of forecast spend. Remember the trap from phase 0: they never stop anything.

### Terraform's state lock

Terraform took a **lease** on the state blob for terminal A's run. Terminal B couldn't get it, so it stopped before reading or writing anything. If a crashed run ever leaves a lock behind, `terraform force-unlock <LOCK_ID>` releases it; only use it when you're sure no run is alive.

## 12. Common errors and troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `No alert email set for the persist stack` | First run without `-AlertEmail` | Add `-AlertEmail`; it's saved for next time |
| Plan wants to change something on the second run | Something outside Terraform changed a resource, or a non-idempotent value | Read the diff; the script stops and names it |
| `AuthorizationFailed` creating policy or role assignments | You're Contributor, not Owner | Preflight checks this; use an Owner account |
| The secrets step fails with Forbidden | Your new Key Vault role hasn't propagated | Deploy-Lab retries for 6 minutes; then rerun `./scripts/New-LabSecrets.ps1` |
| The westus2 NSG was created | The policy assignment hasn't taken effect yet | Delete it, wait, retry |
| `Error acquiring the state lock` when you didn't expect it | Another terminal, or a crashed run | Find the other run; `force-unlock` only if it's dead |
| Budget creation fails with a start-date error | Budgets must start on the first of a month | The code does that; check your clock |

## 13. Checkpoint questions

1. You add the allowed-locations policy to a group that already has a resource in westus2. What happens to that resource?
2. Why does the inherit-tag assignment have a managed identity, and why is its role scoped to the resource group?
3. Your teammate is Owner and runs `az group delete -n rg-p4lab-persist-lab`. What happens, and why?
4. Why does the deploy script run `terraform plan` a second time after applying?
5. `CanNotDelete` or `ReadOnly` on the storage account: which would break the lab, and how?

Answers: [`answers/p02-identity-and-governance/ANSWERS.md`](../../answers/p02-identity-and-governance/ANSWERS.md).

## 14. Cleanup

- Make sure the test NSG and its lock are gone: `az network nsg list -g rg-p4lab-persist-lab -o table` should list only `nsg-p4lab-p4` and `nsg-p4lab-build`.
- If you did 8.7: `az role assignment delete --assignee (az ad group show -g p4lab-operators --query id -o tsv) -g rg-p4lab-persist-lab --role Reader`, then `az ad group delete -g p4lab-operators`.
- Leave the persist stack: it's the persistent part of the lab and costs next to nothing.
